const assert = require("node:assert/strict");
const { randomUUID } = require("node:crypto");
const { readFileSync, readdirSync } = require("node:fs");
const { join } = require("node:path");
const { test } = require("node:test");
const { PGlite } = require("@electric-sql/pglite");

// Use an empty, process-local Postgres. Only the Supabase services outside
// the repository are stubbed. Never read an .env or contact a live database.
const setup = `
  create role anon;
  create role authenticated;
  create role service_role;
  create schema auth;
  create table auth.users (id uuid primary key, email text, raw_user_meta_data jsonb);
  create function auth.uid() returns uuid language sql stable as
    $$ select current_setting('request.jwt.claim.sub', true)::uuid $$;
  grant usage on schema auth to authenticated;
  create schema storage;
  create table storage.buckets (
    id text, name text, public boolean, file_size_limit integer, allowed_mime_types text[]
  );
  create table storage.objects (bucket_id text, name text);
  create function storage.foldername(text) returns text[] language sql immutable as
    $$ select string_to_array($1, '/') $$;
  alter default privileges in schema public grant all on tables to authenticated;
  alter default privileges in schema public grant usage on sequences to authenticated;
`;

test("native match lifecycle with authenticated RLS policies", async (t) => {
  const db = new PGlite();
  t.after(() => db.close());
  await db.exec(setup);
  const migrations = join(__dirname, "..", "migrations");
  for (const file of readdirSync(migrations).filter(f => f.endsWith(".sql")).sort()) {
    try {
      await db.exec(readFileSync(join(migrations, file), "utf8"));
    } catch (error) {
      throw new Error(`${file}: ${error.message}`, { cause: error });
    }
  }
  const rows = async (sql, ...args) => (await db.query(sql, args)).rows;
  const scalar = async (sql, ...args) => {
    const result = await rows(sql, ...args);
    assert.equal(result.length, 1, sql);
    return Object.values(result[0])[0];
  };

  const users = Array.from({ length: 10 }, () => randomUUID());
  for (const [i, id] of users.entries()) {
    await db.query("insert into auth.users (id, email) values ($1, $2)", [id, `test${i}@example.invalid`]);
  }
  await db.exec("set role authenticated");
  const login = i => scalar("select set_config('request.jwt.claim.sub', $1, false)", users[i]);
  await login(0);
  const owner = await scalar("select rpc_bootstrap_or_join_group(null)");
  const group = owner.group_id;
  assert.equal(owner.already_member, false);
  assert.equal(await scalar("select count(*) from seasons"), 0);
  await t.test("new players finish setup once across all groups", async () => {
    assert.equal(await scalar("select player_setup_complete from profiles where id=auth.uid()"), false);
    await db.exec(`
      update profiles set positions = array['FOR','DEF'], dominant_foot='Sol',
        shirt_number=9, player_setup_complete=true where id=auth.uid()
    `);
    assert.equal(await scalar("select primary_position from profiles where id=auth.uid()"), "FOR");
    assert.equal(await scalar("select player_setup_complete from profiles where id=auth.uid()"), true);
  });

  const invite = await scalar("select rpc_get_group_invite_code($1)", group);
  assert.equal(invite, owner.invite_code);

  await t.test("P0 security: anon RPC revocations, column-level invite_code restriction and admin RPC", async () => {
    // Direct select of invite_code or * on groups fails for authenticated
    await assert.rejects(scalar("select invite_code from groups where id=$1", group), /permission denied/);
    await assert.rejects(rows("select * from groups where id=$1", group), /permission denied/);
    // Selecting allowed columns succeeds
    const g = await rows("select id,name,slug,emblem_url,signups_enabled,settings,created_at,updated_at from groups where id=$1", group);
    assert.equal(g.length, 1);
    assert.equal(g[0].id, group);

    // Authenticated cannot execute revoked legacy/service-only RPCs
    await assert.rejects(scalar("select rpc_check_group_status(null)"), /permission denied/);
    await assert.rejects(scalar("select rpc_get_match_og_preview($1)", randomUUID()), /permission denied/);
    await assert.rejects(scalar("select rpc_lookup_password_login('abc', repeat('0', 64))"), /permission denied/);

    // anon cannot execute them either
    await db.exec("reset role");
    await db.exec("set role anon");
    await assert.rejects(scalar("select rpc_check_group_status(null)"), /permission denied/);
    await assert.rejects(scalar("select rpc_get_match_og_preview($1)", randomUUID()), /permission denied/);
    await assert.rejects(scalar("select rpc_lookup_password_login('abc', repeat('0', 64))"), /permission denied/);
    await assert.rejects(scalar("select rpc_get_group_invite_code($1)", group), /permission denied/);
    await assert.rejects(scalar("select rpc_toggle_fee_paid($1,$2,true)", randomUUID(), owner.member_id), /permission denied/);

    // service_role CAN still call rpc_check_group_status (used by password-register)
    await db.exec("reset role");
    await db.exec("set role service_role");
    const status = await scalar("select rpc_check_group_status($1)", invite);
    assert.equal(status.invite_valid, true);
    assert.equal(status.group.id, group);

    await db.exec("reset role");
    await db.exec("set role authenticated");
    await login(0);
  });

  await t.test("an account can complete setup before joining its first group", async () => {
    await login(1);
    assert.equal(await scalar("select count(*) from group_members"), 0);
    assert.equal(await scalar("select count(*) from profiles"), 1);
    await db.exec(`
      update profiles set positions = array['FOR'], dominant_foot='Sağ',
        shirt_number=10, player_setup_complete=true where id=auth.uid()
    `);
    assert.equal(await scalar("select player_setup_complete from profiles where id=auth.uid()"), true);
    const joined = await scalar("select rpc_bootstrap_or_join_group($1)", invite);
    assert.equal(joined.group_id, group);
    assert.equal(joined.already_member, false);
    assert.equal(await scalar("select shirt_number from profiles where id=auth.uid()"), 10);
    assert.equal(await scalar("select player_setup_complete from profiles where id=auth.uid()"), true);

    // Regular member cannot read invite code via RPC or table
    await assert.rejects(scalar("select rpc_get_group_invite_code($1)", group), /yöneticileri/);
    await assert.rejects(scalar("select invite_code from groups where id=$1", group), /permission denied/);

    // Re-submitting same invite code returns already_member: true even if signups_enabled is false
    await login(0);
    await db.query("update groups set signups_enabled=false where id=$1", [group]);
    await login(1);
    const repeatJoin = await scalar("select rpc_bootstrap_or_join_group($1)", invite);
    assert.equal(repeatJoin.status, "already_member");
    assert.equal(repeatJoin.already_member, true);
    assert.equal(repeatJoin.group_id, group);
    await login(0);
    await db.query("update groups set signups_enabled=true where id=$1", [group]);
  });

  for (let i = 2; i < 8; i++) {
    await login(i);
    assert.equal((await scalar("select rpc_bootstrap_or_join_group($1)", invite)).group_id, group);
  }
  await login(0);
  const match = await scalar(`
    insert into matches (group_id, created_by, title, kickoff_at, players_per_side, gk_quota_enabled)
    values ($1,$2, 'Salı', now() + interval '1 day', 3, true) returning id
  `, group, owner.member_id);

  await t.test("separate goalkeeper slots and FIFO promotions on cancel and decline", async () => {
    // Two keepers, four outfield, then one waiting for each role.
    for (let i = 0; i < 8; i++) {
      await login(i);
      const role = i < 2 || i === 7 ? "gk" : "outfield";
      const registration = await scalar("select rpc_join_match($1, $2)", match, role);
      assert.equal(registration.status, i < 6 ? "main" : "waitlist");
      if (i >= 6) assert.equal(registration.waitlist_position, i - 5);
      const repeated = await scalar("select rpc_join_match($1, $2)", match, role);
      assert.equal(repeated.already_registered, true);
    }
    await login(1);
    const cancelled = await scalar("select rpc_cancel_registration($1)", match);
    assert.equal(cancelled.promoted_user_id, users[7]);
    assert.equal(cancelled.waitlist_remaining, 1);
    await login(2);
    const declined = await scalar("select rpc_decline_match($1)", match);
    assert.equal(declined.promoted_user_id, users[6]);
    assert.equal(await scalar("select count(*) from match_registrations where status='main'"), 6);
    assert.equal(await scalar("select count(*) from match_registrations where status='waitlist'"), 0);
    assert.equal(await scalar("select count(*) from match_registrations where promoted_at is not null"), 2);
  });

  await t.test("publish teams, complete via rpc_complete_match, record totals and 10-point optional ballots", async () => {
    await login(0);
    const participants = await rows(`
      select r.id, r.member_id, m.user_id, r.slot_type from match_registrations r
      join group_members m on m.id=r.member_id
      where r.status='main' order by queue_order
    `);
    const teams = participants.map((r, i) => ({
      registrationId: r.id, memberId: r.member_id, team: i % 2 ? "B" : "A",
      pitchX: 50, pitchY: 20 + i * 10,
    }));
    const publish = await scalar(`
      select rpc_save_match_teams($1,$2,'Beyaz','#F2F6F3','Siyah','#1C2420',true,$3)
    `, match, group, JSON.stringify(teams));
    assert.equal(publish.status, "teams_ready");

    // Non-admin cannot complete match
    await login(1);
    await assert.rejects(scalar("select rpc_complete_match($1, 3, 2)", match), /yöneticileri/);
    await login(0);

    // Stale expected_updated_at is rejected
    await assert.rejects(
      scalar("select rpc_complete_match($1, 3, 2, '2000-01-01T00:00:00Z'::timestamptz)", match),
      /değişti/,
    );
    const matchUpdatedAt = await scalar("select updated_at from matches where id=$1", match);
    const completed = await scalar("select rpc_complete_match($1, 3, 2, $2)", match, matchUpdatedAt);
    assert.equal(completed.status, "completed");
    assert.equal(completed.score_a, 3);
    assert.equal(completed.score_b, 2);
    assert.ok(completed.voting_closes_at);

    // Updating score on already-completed match preserves voting_closes_at
    const scoreEdit = await scalar("select rpc_complete_match($1, 3, 2)", match);
    assert.equal(scoreEdit.voting_closes_at, completed.voting_closes_at);

    const pending = () => scalar("select rpc_pending_match_rating(array[$1]::uuid[])", group);
    const totals = changes => scalar("select rpc_save_match_totals($1,$2,$3)", group, match, JSON.stringify(changes));
    const changes = [
      { member_id: participants[2].member_id, team: "A", old_goals: 0, old_assists: 0, goals: 2, assists: 0 },
      { member_id: participants[4].member_id, team: "A", old_goals: 0, old_assists: 0, goals: 0, assists: 2 },
    ];
    const beforeTotalsUpdatedAt = await scalar("select updated_at from matches where id=$1", match);
    await totals(changes);
    const afterTotalsUpdatedAt = await scalar("select updated_at from matches where id=$1", match);
    assert.ok(afterTotalsUpdatedAt >= beforeTotalsUpdatedAt);

    const eventCounts = () => rows("select count(scorer_member_id) as goals,count(assist_member_id) as assists from match_goals where match_id=$1", match);
    assert.deepEqual(await eventCounts(), [{ goals: 2, assists: 2 }]);
    await assert.rejects(totals([{ ...changes[0], old_goals: 2, goals: 1 }, changes[1]]), /değişti/);
    await assert.rejects(totals([{ ...changes[0], team: "B" }]), /kadro/);
    assert.deepEqual(await eventCounts(), [{ goals: 2, assists: 2 }]);
    await totals([{ ...changes[1], old_assists: 2, assists: 1 }]);
    assert.deepEqual(await eventCounts(), [{ goals: 2, assists: 1 }]);
    await login(1);
    assert.equal(await pending(), null);
    await assert.rejects(totals(changes), /yöneticiler/);

    for (const [i, voter] of participants.entries()) {
      await login(users.indexOf(voter.user_id));
      // 1..10 point ratings: (8+10+6+10+8)/5 = 8.4
      const ratings = participants.filter(r => r.id !== voter.id && r.slot_type !== "gk").map((r, j) => ({
        target_member_id: r.member_id, is_mvp_vote: j === 0,
        attributes: { pace: 8, shooting: 10, passing: 6, defending: 10, physical: 8 },
      }));
      const vote = ballot => scalar("select rpc_submit_match_ratings($1,$2)", match, JSON.stringify(ballot));
      assert.equal((await pending()).id, match);
      const one = { ...ratings[0], is_mvp_vote: false };
      const keeper = participants.find(p => p.slot_type === "gk" && p.id !== voter.id);
      await assert.rejects(vote([{ ...one, target_member_id: keeper.member_id }]), /saha oyuncularını/);
      await assert.rejects(vote([{ ...one, target_member_id: voter.member_id }]), /Kendinize/);
      await assert.rejects(vote([one, one]), /bir kez/);
      await assert.rejects(vote([ratings[0], { ...ratings[1], is_mvp_vote: true }]), /en fazla/);
      await assert.rejects(vote([{ ...one, attributes: { pace: 8 } }]), /1 ile 10/);
      await assert.rejects(vote([{ ...one, attributes: { pace: 11, shooting: 8, passing: 8, defending: 8, physical: 8 } }]), /1 ile 10/);
      await assert.rejects(vote([{ ...one, attributes: { pace: 8, shooting: 8, passing: 8, defending: 8, physical: 8, extra: 1 } }]), /1 ile 10/);
      await assert.rejects(vote([{ target_member_id: one.target_member_id }]), /genel puan/);
      await assert.rejects(vote([{ ...one, overall: 11 }]), /Genel puan/);
      await assert.rejects(vote([{ ...one, overall: 7.5 }]), /Genel puan/);
      await assert.rejects(vote([{ target_member_id: one.target_member_id, overall: 7, attributes: { pace: 8 } }]), /1 ile 10/);
      if (i === 0) {
        // Overall only: the skill breakdown is optional and the overall is stored as-is.
        await vote([{ target_member_id: one.target_member_id, overall: 9 }]);
        assert.deepEqual(
          await scalar("select jsonb_build_object('score', score::float, 'attrs', attributes) from match_ratings where match_id=$1", match),
          { score: 9, attrs: null },
        );
        // Overall wins over the skill average when both are sent.
        await vote([{ ...one, overall: 3 }]);
        assert.equal(await scalar("select score::float from match_ratings where match_id=$1", match), 3);
        await vote([one]);
        await vote([]);
        assert.equal(await scalar("select count(*) from match_ratings where match_id=$1", match), 0);
        assert.equal(await pending(), null);
      }
      const result = await vote(i === 1 ? [] : i === 0 ? [one] : ratings);
      assert.equal(result.saved_count, i === 1 ? 0 : i === 0 ? 1 : ratings.length);
      assert.equal(result.voters_count, i + 1);
      assert.equal(await pending(), null);
      const summary = await scalar("select rpc_get_match_voting_summary($1)", match);
      assert.equal(summary.has_caller_voted, true);
      if (i < participants.length - 1) assert.equal(summary.players.length, 0);
      else {
        assert.equal(summary.players.length, 4);
        for (const p of summary.players) assert.equal(p.avg_rating, 8.4);
      }
      assert.equal(result.auto_revealed, i === participants.length - 1);
    }
    const board = await scalar("select rpc_get_leaderboard($1)", group);
    assert.equal(board.completed_matches_count, 1);
    assert.equal(board.players.find(p => p.member_id === changes[0].member_id).goals, 2);
    assert.equal(board.players.find(p => p.member_id === changes[1].member_id).assists, 1);
    assert.equal(board.players.find(p => p.member_id === changes[0].member_id).avg_rating, 8.4);
    const form = await rows("select * from rpc_get_roster_form($1)", group);
    for (const player of participants) {
      const f = form.find(p => p.member_id === player.member_id);
      if (player.slot_type === "gk") assert.equal(f.avg_rating, null);
      else assert.equal(Number(f.avg_rating), 8.4);
    }
    assert.equal(await scalar("select count(*) from rpc_get_player_star_cards($1)", group), 8);
    assert.ok(await scalar("select mvp_member_id from matches where id=$1", match));
  });

  await t.test("a second organizer sees only their own group", async () => {
    await login(8);
    const second = await scalar("select rpc_create_group('Çarşamba')");
    assert.notEqual(second.group_id, group);
    assert.equal(second.role, "owner");
    assert.equal(await scalar("select count(*) from seasons"), 0);
    assert.equal(await scalar("select id from groups"), second.group_id);
    assert.equal(await scalar("select count(*) from matches"), 0);
    assert.equal(await scalar("select count(*) from match_registrations"), 0);
    assert.equal(await scalar("select count(*) from match_activity_log"), 0);
    assert.equal(await scalar("select count(*) from profiles"), 1);
    await assert.rejects(rows("select * from rpc_get_roster_form($1)", group), /üye/);
    assert.deepEqual(await rows("select recent_form, avg_rating from rpc_get_roster_form($1)", second.group_id),
      [{ recent_form: [], avg_rating: null }]);
    await assert.rejects(scalar("select rpc_join_match($1)", match), /üye/);
    await assert.rejects(scalar("select rpc_toggle_fee_paid($1,$2,true)", match, owner.member_id), /bulunamadı/);
    await assert.rejects(scalar("select rpc_save_match_totals($1,$2,'[]'::jsonb)", second.group_id, match), /istatistikleri/);
    const other = await scalar("select rpc_bootstrap_or_join_group($1)", invite);
    assert.equal(other.group_id, group);
    assert.equal(other.role, "member");
    assert.equal(await scalar("select count(*) from groups"), 2);
    assert.equal(await scalar("select count(*) from matches"), 1);
    assert.equal(await scalar("select is_group_admin($1)", group), false);
    assert.equal(await scalar("select is_group_admin($1)", second.group_id), true);
    await assert.rejects(scalar("select rpc_toggle_fee_paid($1,$2,true)", match, second.member_id), /bulunamadı/);
    await assert.rejects(scalar("select rpc_toggle_fee_paid($1,$2,true)", match, owner.member_id), /kendi ödemeni/);
  });

  await t.test("ordinary queue order survives a duplicate request and two withdrawals", async () => {
    await login(0);
    const next = await scalar(`
      insert into matches (group_id, created_by, title, kickoff_at, players_per_side)
      values ($1, $2, 'Salı #2', now() + interval '7 days', 3) returning id
    `, group, owner.member_id);
    for (let i = 0; i < 8; i++) {
      await login(i);
      await scalar("select rpc_join_match($1)", next);
    }
    await login(6);
    const repeated = await scalar("select rpc_join_match($1)", next);
    assert.equal(repeated.waitlist_position, 1);
    for (let i = 0; i < 2; i++) {
      await login(i);
      const cancel = await scalar("select rpc_cancel_registration($1)", next);
      assert.equal(cancel.promoted_user_id, users[6 + i]);
      assert.equal(cancel.waitlist_remaining, 1 - i);
    }
    assert.equal(await scalar(
      "select count(*) from match_registrations where match_id=$1 and status='main'", next
    ), 6);
  });

  const newMatch = (title, side, quota = false, gkCount = 1) => {
    return scalar(`
      insert into matches (group_id, created_by, title, kickoff_at, players_per_side, gk_quota_enabled, gk_quota_count)
      values ($1, $2, $3, now() + interval '2 days', $4, $5, $6) returning id
    `, group, owner.member_id, title, side, quota, gkCount);
  };
  const queue = id => rows(`
    select g.user_id, r.status, r.slot_type, r.waitlist_position from match_registrations r
    join group_members g on g.id=r.member_id where r.match_id=$1 order by r.queue_order
  `, id);

  await t.test("Saha hesabı: members can only report and withdraw their own eligible payments", async () => {
    await login(0);
    const id = await newMatch("Saha hesabı", 3, true);
    const members = [];
    for (let i = 0; i < 7; i++) {
      await login(i);
      const reg = await scalar("select rpc_join_match($1,$2)", id, i === 1 ? "gk" : "outfield");
      assert.equal(reg.status, i < 6 ? "main" : "waitlist");
      members.push(reg.member_id);
    }
    const mark = (i, paid) => scalar("select rpc_toggle_fee_paid($1,$2,$3)", id, members[i], paid);
    await login(2);
    await assert.rejects(mark(2, true), /saha hesabı kapalı/);
    await login(0);
    await db.query("update groups set settings=jsonb_set(settings,'{feature_toggles,fee_ledger}','true') where id=$1", [group]);
    await scalar("select rpc_set_match_fee($1,1500,true)", id);
    const before = await queue(id);

    await login(2);
    await assert.rejects(scalar("select rpc_set_match_fee($1,1,false)", id), /yöneticiler/);
    await assert.rejects(mark(3, true), /kendi ödemeni/);
    assert.deepEqual(await rows(`
      update match_registrations set fee_paid=true
      where group_id=$1 and match_id=$2 and member_id=$3 returning id
    `, group, id, members[2]), []);
    const reported = await mark(2, true);
    assert.equal(reported.fee_paid, true);
    assert.equal(reported.fee_self_reported, true);
    assert.ok(reported.fee_paid_at);
    assert.deepEqual(await mark(2, true), reported);
    await login(3);
    await assert.rejects(mark(2, false), /kendi ödemeni/);
    await login(2);
    const withdrawn = await mark(2, false);
    assert.equal(withdrawn.fee_paid, false);
    assert.equal(withdrawn.fee_paid_at, null);
    assert.equal(withdrawn.fee_self_reported, false);
    await mark(2, true);

    await login(0);
    assert.equal((await mark(2, false)).fee_paid, false);
    const recorded = await mark(2, true);
    assert.equal(recorded.fee_self_reported, false);
    await login(2);
    assert.deepEqual(await mark(2, true), recorded);
    await assert.rejects(mark(2, false), /Yöneticinin/);
    assert.deepEqual(await queue(id), before);

    await login(1);
    await assert.rejects(mark(1, true), /muaf/);
    await login(6);
    await assert.rejects(mark(6, true), /asil kadroda/);
    await login(4);
    assert.equal((await scalar("select rpc_cancel_registration($1)", id)).promoted_user_id, users[6]);
    await assert.rejects(mark(4, true), /asil kadroda/);
    await login(6);
    assert.equal((await mark(6, true)).fee_paid, true);
    await login(0);
    await db.query("update matches set status='cancelled' where id=$1 and group_id=$2", [id, group]);
    await login(3);
    await assert.rejects(mark(3, true), /saha hesabı kapalı/);
    // A completed match still accepts reports from its original lineup.
    assert.equal((await scalar("select rpc_toggle_fee_paid($1,$2,true)", match, members[3])).fee_self_reported, true);
    await login(0);
    await db.query("update groups set settings=settings #- '{feature_toggles,fee_ledger}' where id=$1", [group]);
  });

  await t.test("P0 slot_type switch promotes compatible waitlist & capacity trigger blocks overflow", async () => {
    await login(0);
    // 3v3 with gk_quota_count=2 => 2 GK + 4 outfield
    const id = await newMatch("Mevki Geçişi", 3, true, 2);
    // 1 GK (user 0) + 4 outfield (users 1..4) in main, then 1 outfield (user 5) on waitlist
    await scalar("select rpc_join_match($1, 'gk')", id);
    for (let i = 1; i <= 5; i++) {
      await login(i);
      const r = await scalar("select rpc_join_match($1, 'outfield')", id);
      assert.equal(r.status, i <= 4 ? "main" : "waitlist");
    }
    // Now user 1 (main outfield) switches to 'gk' -> MUST immediately promote user 5 (waitlist outfield)
    await login(1);
    const switched = await scalar("select rpc_join_match($1, 'gk')", id);
    assert.equal(switched.slot_type, "gk");
    assert.equal(switched.promoted_user_id, users[5]);
    assert.equal(switched.main_count, 6);
    assert.equal(switched.waitlist_count, 0);

    // Direct admin update to exceed capacity MUST be rejected by trg_z_check_registration_capacity
    await login(6);
    await scalar("select rpc_join_match($1, 'outfield')", id); // waitlist
    await login(0);
    const m6 = await scalar("select id from group_members where group_id=$1 and user_id=$2", group, users[6]);
    await assert.rejects(
      db.query("update match_registrations set status='main' where match_id=$1 and member_id=$2", [id, m6]),
      /kontenjanı dolu/,
    );

    // rpc_set_match_attendance: mark user 2 no_show, fill with user 6, then restoring user 2 MUST fail
    const m2 = await scalar("select id from group_members where group_id=$1 and user_id=$2", group, users[2]);
    await login(1);
    await assert.rejects(scalar("select rpc_set_match_attendance($1, $2, 'no_show')", id, m2), /yöneticileri/);
    await login(0);
    const noShow = await scalar("select rpc_set_match_attendance($1, $2, 'no_show')", id, m2);
    assert.equal(noShow.status, "no_show");
    assert.equal(noShow.changed, true);

    // Fill the opened outfield spot directly via admin update on waitlisted user 6
    await db.query("update match_registrations set status='main' where match_id=$1 and member_id=$2", [id, m6]);
    // Restoring user 2 to main would exceed capacity -> rejected!
    await assert.rejects(scalar("select rpc_set_match_attendance($1, $2, 'main')", id, m2), /kontenjanı dolu/);

    // Mark user 6 no_show, now restoring user 2 succeeds
    await scalar("select rpc_set_match_attendance($1, $2, 'no_show')", id, m6);
    const restored = await scalar("select rpc_set_match_attendance($1, $2, 'main')", id, m2);
    assert.equal(restored.status, "main");
    assert.equal(restored.changed, true);
  });

  await t.test("only admins change the roster after kickoff", async () => {
    await login(0);
    const id = await newMatch("Başladı", 3);
    for (let i = 0; i < 7; i++) {
      await login(i);
      await scalar("select rpc_join_match($1)", id);
    }
    await login(0);
    await db.query("update matches set kickoff_at=now()-interval '5 minutes' where id=$1", [id]);
    await login(2);
    await assert.rejects(scalar("select rpc_cancel_registration($1)", id), /Maç başladı/);
    await assert.rejects(scalar("select rpc_decline_match($1)", id), /Maç başladı/);
    await login(7);
    await assert.rejects(scalar("select rpc_join_match($1)", id), /Maç başladı/);
    await login(0);
    const member = await scalar("select id from group_members where group_id=$1 and user_id=$2", group, users[2]);
    const removed = await scalar("select rpc_cancel_registration($1,$2)", id, member);
    assert.equal(removed.promoted_user_id, users[6]);
  });

  await t.test("capacity changes keep the squad and promote substitutes in queue order", async () => {
    await login(0);
    const id = await newMatch("Kontenjan", 3);
    for (let i = 0; i < 8; i++) {
      await login(i);
      await scalar("select rpc_join_match($1)", id);
    }
    assert.deepEqual((await queue(id)).slice(5).map(r => [r.status, r.waitlist_position]),
      [["main", null], ["waitlist", 1], ["waitlist", 2]]);
    await login(3);
    await db.query("update matches set players_per_side=4 where id=$1", [id]);
    assert.equal(await scalar("select players_per_side from matches where id=$1", id), 3);
    await login(0);
    await db.query("update matches set players_per_side=4 where id=$1", [id]);
    assert.deepEqual((await queue(id)).map(r => r.status), Array(8).fill("main"));
    assert.equal(await scalar(
      "select count(*) from match_activity_log where match_id=$1 and metadata->>'reason'='capacity'", id), 2);
    await assert.rejects(
      db.query("update matches set players_per_side=3 where id=$1", [id]), /yetersiz/);

    const keepers = await newMatch("Kaleci kotası", 3, true);
    for (let i = 0; i < 8; i++) {
      await login(i);
      await scalar("select rpc_join_match($1,$2)", keepers, i === 0 || i === 6 ? "gk" : "outfield");
    }
    await login(0);
    await db.query("update matches set players_per_side=4 where id=$1", [keepers]);
    assert.deepEqual((await queue(keepers)).slice(6).map(r => [r.user_id, r.status, r.waitlist_position]),
      [[users[6], "waitlist", 1], [users[7], "main", null]]);
  });

  await t.test("admin dates include both Istanbul boundaries and update existing matches", async () => {
    await login(1);
    const createSeason = () => scalar(`
      insert into seasons (group_id,name,start_date,end_date,is_active)
      values ($1,'Kış Ligi','2030-12-19','2031-02-06',true) returning id
    `, group);
    await assert.rejects(createSeason(), /row-level security/);
    await login(0);
    const winter = await createSeason();
    const fixture = await scalar(`
      insert into matches (group_id, created_by, title, kickoff_at, players_per_side)
      values ($1,$2,'Gece maçı','2030-12-18 20:59Z',5) returning id
    `, group, owner.member_id);
    const season = () => scalar("select season_id from matches where id=$1", fixture);
    const move = date => scalar("update matches set kickoff_at=$2 where id=$1 returning season_id", fixture, date);
    assert.equal(await season(), null);
    assert.equal(await move("2030-12-18 21:00Z"), winter);
    assert.equal(await move("2031-02-06 20:59Z"), winter);
    assert.equal(await move("2031-02-06 21:00Z"), null);
    await db.query("update seasons set end_date=null where id=$1", [winter]);
    assert.equal(await season(), winter);
    const spring = await scalar(`
      insert into seasons (group_id,name,start_date)
      values ($1,'Bahar','2031-02-01') returning id
    `, group);
    assert.equal(await season(), winter);
    await db.query("update seasons set is_active=true where id=$1", [spring]);
    assert.equal(await season(), spring);
    await db.query("delete from seasons where id=$1", [spring]);
    assert.equal(await season(), winter);
    await db.query("update seasons set end_date='2031-02-06' where id=$1", [winter]);
    assert.equal(await season(), null);
    await assert.rejects(db.query("update seasons set end_date='2030-12-18' where id=$1", [winter]), /seasons_date_order_chk/);
    await db.query("update seasons set start_date='2000-01-01',end_date=null where id=$1", [winter]);
    assert.equal((await scalar("select rpc_get_leaderboard($1,$2)", group, winter)).completed_matches_count, 1);
  });

  await t.test("roster averages only revealed 10-point scores in the last three appearances", async () => {
    await db.exec("reset role");
    const members = await rows("select id from group_members where group_id=$1 and user_id<>$2 order by id limit 2", group, users[0]);
    // Four appearances, a newer waitlist slot and a match still open.
    // Only the middle two revealed ratings (6 and 10) should count -> average = 8.
    for (const [i, team, a, b, score] of [
      [0, "B", 4, 1, 2], [1, "A", 5, 2, 6], [2, "B", 2, 2, 10],
      [3, "B", 4, 2, 4], [4, null, 3, 3, null], [5, "A", null, null, null],
    ]) {
      const id = await scalar(`
        insert into matches (group_id,title,kickoff_at,status,score_a,score_b,voting_closes_at)
        values ($1,'Form',now()+($2::int+10)*interval '1 day',$3,$4,$5,now()+
          case when $2 = 3 then interval '1 day' else interval '-1 day' end) returning id
      `, group, i, i === 5 ? "open" : "completed", a, b);
      await db.query(`insert into match_registrations(match_id,member_id,team,status)
        values ($1,$2,$3,$4)`, [id, owner.member_id, team, team ? "main" : "waitlist"]);
      if (score === null) continue;
      for (const voter of members.slice(0, i === 1 ? 2 : 1)) {
        await db.query("insert into match_registrations(match_id,member_id,team) values ($1,$2,'A')", [id, voter.id]);
        await db.query(`insert into match_ratings(match_id,target_member_id,voter_member_id,score)
          values ($1,$2,$3,$4)`, [id, owner.member_id, voter.id, score]);
      }
    }
    await db.exec("set role authenticated");
    await login(0);
    const result = await rows("select * from rpc_get_roster_form($1) where member_id=$2", group, owner.member_id);
    assert.deepEqual(result[0].recent_form, ["G", "B", "M"]);
    assert.equal(Number(result[0].avg_rating), 8);

    // Finalize expired voting windows via rpc_finalize_expired_voting (matches i=0,1,2,4 are completed & expired)
    const finalized = await scalar("select rpc_finalize_expired_voting($1)", group);
    assert.equal(finalized.finalized_count, 4);
    const finalizedAgain = await scalar("select rpc_finalize_expired_voting($1)", group);
    assert.equal(finalizedAgain.finalized_count, 0);

    // Leaderboard duos join works cleanly (pair owner + members[0] on same team in 2nd completed match)
    await db.exec("reset role");
    const duoMatch = await scalar(`
      insert into matches (group_id,title,kickoff_at,status,score_a,score_b)
      values ($1,'Duo',now()-interval '20 days','completed',3,1) returning id
    `, group);
    await db.query("insert into match_registrations(match_id,member_id,team) values ($1,$2,'A'),($1,$3,'A')", [duoMatch, owner.member_id, members[0].id]);
    await db.exec("set role authenticated");
    await login(0);
    const lb = await scalar("select rpc_get_leaderboard($1)", group);
    assert.ok(Array.isArray(lb.duos));
    assert.ok(lb.duos.length >= 1);
    assert.ok(lb.duos[0].member_a_name);
    assert.ok(lb.duos[0].member_b_name);
    assert.ok(lb.duos[0].matches_together >= 2);
  });

  await t.test("leaving releases places and revokes access, rejoining restores history only", async () => {
    await login(0);
    const side = await scalar("select rpc_create_group('Akşam Ekibi')");
    const gid = side.group_id;
    const code = await scalar("select rpc_get_group_invite_code($1)", gid);
    const fixture = async title => scalar(`
      insert into matches(group_id,created_by,title,kickoff_at,players_per_side,gk_quota_enabled)
      values ($1,$2,$3,now()+interval '3 days',3,false) returning id
    `, gid, side.member_id, title);
    const id = await fixture("Gelecek maç");
    const past = await fixture("Geçmiş maç");
    const members = [side.member_id];
    for (let i = 0; i < 8; i++) {
      await login(i);
      if (i) members.push((await scalar("select rpc_bootstrap_or_join_group($1)", code)).member_id);
      await scalar("select rpc_join_match($1)", id);
      if (i < 6) await scalar("select rpc_join_match($1)", past);
    }
    await login(0);
    await db.query("update matches set status='completed',score_a=2,score_b=1 where id=$1", [past]);
    await db.query("insert into seasons (group_id,name,start_date) values ($1,'İlk sezon',current_date)", [gid]);
    const venue = await scalar("insert into venues (group_id,name) values ($1,'Akşam Sahası') returning id", gid);
    await db.query("update matches set venue_id=$1 where group_id=$2", [venue, gid]);
    await scalar("select rpc_set_member_role($1,'admin')", members[1]);
    await assert.rejects(scalar("select rpc_leave_group($1)", gid), /devret/);
    await login(8);
    await assert.rejects(scalar("select rpc_leave_group($1)", gid), /üye/);
    await assert.rejects(scalar("select rpc_delete_group($1,'Akşam Ekibi')", gid), /kurucu/);
    await login(1);
    await assert.rejects(scalar("select rpc_delete_group($1,'Akşam Ekibi')", gid), /kurucu/);
    await scalar("select rpc_leave_group($1)", gid);
    assert.equal(await scalar("select is_group_member($1)", gid), false);
    assert.equal(await scalar("select is_group_member($1)", group), true);
    assert.equal(await scalar("select count(*) from matches where group_id=$1", gid), 0);
    await assert.rejects(scalar("select rpc_join_match($1)", id), /üye/);
    await assert.rejects(scalar("select rpc_leave_group($1)", gid), /üye/);
    await login(0);
    assert.equal(await scalar("select count(*) from rpc_get_roster_form($1)", gid), 7);
    assert.equal(await scalar("select count(*) from match_registrations where match_id=$1 and member_id=$2 and status='main'", past, members[1]), 1);
    assert.equal(await scalar("select status from match_registrations where match_id=$1 and member_id=$2", id, members[6]), "main");
    await assert.rejects(scalar("select rpc_join_match($1,'outfield',$2)", id, members[1]), /artık/);
    await assert.rejects(scalar("select rpc_set_member_role($1,'owner')", members[1]), /artık/);
    await db.query("update groups set signups_enabled=false where id=$1", [gid]);
    await login(1);
    await assert.rejects(scalar("select rpc_bootstrap_or_join_group($1)", code), /kapalı/);
    await login(0);
    await db.query("update groups set signups_enabled=true where id=$1", [gid]);
    await login(1);
    const back = await scalar("select rpc_bootstrap_or_join_group($1)", code);
    assert.equal(back.role, "member");
    assert.equal(back.member_id, members[1]);
    assert.equal(await scalar("select is_group_admin($1)", gid), false);
    await login(7);
    await scalar("select rpc_leave_group($1)", gid);
    await login(0);
    assert.equal(await scalar("select count(*) from match_registrations where match_id=$1 and status='waitlist'", id), 0);
    await db.query("update matches set status='locked' where id=$1", [id]);
    await login(2);
    await assert.rejects(scalar("select rpc_leave_group($1)", gid), /kilitlendi/);
    assert.equal(await scalar("select is_group_member($1)", gid), true);
    await login(0);
    await db.query("update matches set status='open',kickoff_at=now()-interval '3 minutes' where id=$1", [id]);
    await login(2);
    await assert.rejects(scalar("select rpc_leave_group($1)", gid), /Başlamış/);
    assert.equal(await scalar("select is_group_member($1)", gid), true);
    await login(0);
    await db.query("delete from groups where id=$1", [gid]);
    assert.equal(await scalar("select is_group_owner($1)", gid), true);
    await assert.rejects(scalar("select rpc_delete_group($1,'Yanlış ad')", gid), /eşleşmiyor/);
    await scalar("select rpc_set_member_role($1,'owner')", members[2]);
    await assert.rejects(scalar("select rpc_delete_group($1,'Akşam Ekibi')", gid), /kurucu/);
    await login(2);
    await scalar("select rpc_delete_group($1,'Akşam Ekibi')", gid);
    assert.equal(await scalar("select is_group_member($1)", group), true);
    await assert.rejects(scalar("select rpc_bootstrap_or_join_group($1)", code), /Geçersiz/);
    await db.exec("reset role");
    assert.equal(await scalar("select count(*) from groups where id=$1", gid), 0);
    for (const table of ["venues", "seasons", "matches", "match_registrations", "match_activity_log", "group_members"]) {
      assert.equal(await scalar(`select count(*) from ${table} where group_id=$1`, gid), 0, table);
    }
    assert.equal(await scalar("select count(*) from abonman_private.departed_members where group_id=$1", gid), 0);
    assert.equal(await scalar("select count(*) from profiles"), users.length);
    await db.exec("set role authenticated");
    await login(0);
  });

  await t.test("admins remove players with promotion, never across groups or above their role", async () => {
    await login(0);
    const side = await scalar("select rpc_create_group('Pazar Ekibi')");
    const gid = side.group_id;
    const code = await scalar("select rpc_get_group_invite_code($1)", gid);
    const id = await scalar(`
      insert into matches(group_id,created_by,title,kickoff_at,players_per_side,gk_quota_enabled)
      values ($1,$2,'Pazar maçı',now()+interval '2 hours',3,false) returning id
    `, gid, side.member_id);
    const members = [side.member_id];
    for (let i = 0; i < 7; i++) {
      await login(i);
      if (i) members.push((await scalar("select rpc_bootstrap_or_join_group($1)", code)).member_id);
      await scalar("select rpc_join_match($1)", id);
    }
    assert.equal(await scalar("select status from match_registrations where match_id=$1 and member_id=$2", id, members[6]), "waitlist");
    await login(0);
    await scalar("select rpc_set_member_role($1,'admin')", members[1]);
    await scalar("select rpc_set_member_role($1,'admin')", members[4]);

    await login(2);
    await assert.rejects(scalar("select rpc_remove_group_member($1)", members[3]), /yetkin yok/);
    await login(8);
    const other = await scalar("select rpc_create_group('Başka Grup')");
    await assert.rejects(scalar("select rpc_remove_group_member($1)", members[3]), /yetkin yok/);
    await scalar("select rpc_delete_group($1,'Başka Grup')", other.group_id);
    await login(1);
    await assert.rejects(scalar("select rpc_remove_group_member($1)", members[0]), /kurucu/);
    await assert.rejects(scalar("select rpc_remove_group_member($1)", members[4]), /yalnızca kurucu/);
    await assert.rejects(scalar("select rpc_remove_group_member($1)", members[1]), /Kendini/);

    await scalar("select rpc_remove_group_member($1)", members[2]);
    await assert.rejects(scalar("select rpc_remove_group_member($1)", members[2]), /artık/);
    assert.equal(await scalar("select status from match_registrations where match_id=$1 and member_id=$2", id, members[6]), "main");
    const removed = (await rows("select status,is_late_cancel from match_registrations where match_id=$1 and member_id=$2", id, members[2]))[0];
    assert.deepEqual(removed, { status: "cancelled", is_late_cancel: false });
    await login(2);
    assert.equal(await scalar("select is_group_member($1)", gid), false);
    await assert.rejects(scalar("select rpc_join_match($1)", id), /üye/);
    assert.equal((await scalar("select rpc_bootstrap_or_join_group($1)", code)).member_id, members[2]);

    await login(0);
    await scalar("select rpc_remove_group_member($1)", members[4]);
    await scalar("select rpc_delete_group($1,'Pazar Ekibi')", gid);
  });

  await t.test("a block is private to the blocker, follows the account and leaves the squad alone", async () => {
    await login(0);
    const side = await scalar("select rpc_create_group('Engel Ekibi')");
    const gid = side.group_id;
    const code = await scalar("select rpc_get_group_invite_code($1)", gid);
    const guest = await scalar("insert into group_members(group_id,is_guest,guest_name) values ($1,true,'Misafir') returning id", gid);
    const id = await scalar("insert into matches(group_id,created_by,title,kickoff_at) values ($1,$2,'Engel maçı',now()+interval '2 days') returning id", gid, side.member_id);
    const members = [side.member_id];
    for (const i of [1, 2]) {
      await login(i);
      members.push((await scalar("select rpc_bootstrap_or_join_group($1)", code)).member_id);
      await scalar("select rpc_join_match($1)", id);
    }
    const squad = () => rows("select member_id,status,queue_order from match_registrations where match_id=$1 order by queue_order", id);
    const before = await squad();
    const list = () => scalar("select rpc_get_blocked_users()");

    await login(1);
    assert.deepEqual(await list(), []);
    await assert.rejects(scalar("select rpc_block_member($1)", members[1]), /Kendini/);
    await assert.rejects(scalar("select rpc_block_member($1)", guest), /hesabı olan/);
    await assert.rejects(scalar("select rpc_block_member($1)", randomUUID()), /bulunamadı/);
    const blocked = await scalar("select rpc_block_member($1)", members[2]);
    assert.equal(blocked.length, 1);
    assert.equal(blocked[0].blocked_id, users[2]);
    assert.ok(blocked[0].blocked_name);
    assert.ok(blocked[0].member_ids.includes(members[2]));
    for (const memberId of blocked[0].member_ids) {
      assert.equal(await scalar("select is_group_member(group_id) from group_members where id=$1", memberId), true);
    }
    assert.deepEqual(await scalar("select rpc_block_member($1)", members[2]), blocked, "blocking twice changes nothing");
    assert.deepEqual(await squad(), before);
    await assert.rejects(rows("select * from abonman_private.user_blocks"), /permission denied/);

    // Nobody else sees the block, not even the owner or the blocked player.
    for (const i of [0, 2]) {
      await login(i);
      assert.deepEqual(await list(), []);
    }
    await login(8);
    await assert.rejects(scalar("select rpc_block_member($1)", members[2]), /bulunamadı/);
    assert.deepEqual(await scalar("select rpc_unblock_user($1)", users[2]), []);

    // Leaving and rejoining does not lift the block. The old membership stays
    // listed so the name also stays hidden in past match logs.
    await login(2);
    await scalar("select rpc_leave_group($1)", gid);
    await login(1);
    assert.ok((await list())[0].member_ids.includes(members[2]));
    await login(2);
    await scalar("select rpc_bootstrap_or_join_group($1)", code);
    await login(1);
    assert.ok((await list())[0].member_ids.includes(members[2]));
    assert.deepEqual(await scalar("select rpc_unblock_user($1)", users[2]), []);
    assert.deepEqual(await list(), []);

    await db.exec("reset role");
    await db.exec("set role anon");
    for (const call of ["rpc_get_blocked_users()", `rpc_block_member('${members[2]}')`, `rpc_unblock_user('${users[2]}')`]) {
      await assert.rejects(scalar(`select ${call}`), /permission denied/);
    }
    await db.exec("reset role");
    await db.exec("set role authenticated");
    await login(0);
    await scalar("select rpc_delete_group($1,'Engel Ekibi')", gid);
  });

  await t.test("independent counters preserve existing linked goals, reject stale edits and respect the assist toggle", async () => {
    await login(0);
    const id = await scalar("insert into matches(group_id,title,kickoff_at) values ($1,'Goller',now()+interval '1 day') returning id", group);
    const second = await scalar("select id from group_members where user_id=$1 and group_id=$2", users[3], group);
    await db.query("insert into match_registrations(match_id,member_id,team) values ($1,$2,'A'),($1,$3,'A')", [id, owner.member_id, second]);
    const pair = await scalar("insert into match_goals(match_id,team,scorer_member_id,assist_member_id) values ($1,'A',$2,$3) returning id", id, owner.member_id, second);
    const update = changes => scalar("select rpc_save_match_totals($1,$2,$3)", group, id, JSON.stringify(changes));
    const scorer = { member_id: owner.member_id, team: "A", goals: 2, assists: 0, old_goals: 1, old_assists: 0 };
    await update([scorer]);
    await assert.rejects(update([scorer]), /değişti/);
    assert.equal(await scalar("select assist_member_id from match_goals where id=$1", pair), second);
    await update([{ ...scorer, old_goals: 2, goals: 0 }]);
    assert.equal(await scalar("select scorer_member_id from match_goals where id=$1", pair), null);
    assert.equal(await scalar("select assist_member_id from match_goals where id=$1", pair), second);
    const helper = { member_id: second, team: "A", goals: 0, assists: 0, old_goals: 0, old_assists: 1 };
    const settings = await scalar("select settings from groups where id=$1", group);
    await db.query("update groups set settings=jsonb_set(settings,'{feature_toggles,assists}','false') where id=$1", [group]);
    await assert.rejects(update([helper]), /asist kaydı kapalı/);
    await db.query("update groups set settings=$2 where id=$1", [group, JSON.stringify(settings)]);
    await update([helper]);
    assert.equal(await scalar("select count(*) from match_goals where match_id=$1", id), 0);
  });

  await t.test("primary keepers have no skills, 10-point initial ratings work and M1 historical ratings survive position/departure changes", async () => {
    await login(3);
    await db.exec("update profiles set positions=array['KL','DEF'] where id=auth.uid()");
    await login(0);
    const keeper = await scalar("select id from group_members where group_id=$1 and user_id=$2", group, users[3]);
    const field = await scalar("select id from group_members where group_id=$1 and user_id=$2", group, users[4]);
    const scores = { pace: 8, shooting: 10, passing: 6, defending: 10, physical: 8, goalkeeping: 2 };
    const set = who => scalar("select rpc_set_initial_player_ratings($1,$2)", who, JSON.stringify(scores));
    await assert.rejects(set(keeper), /Kalecilere/);
    await assert.rejects(
      scalar("select rpc_set_initial_player_ratings($1,$2)", owner.member_id, JSON.stringify({ pace: 11, shooting: 5, passing: 5, defending: 5, physical: 5 })),
      /0 ile 10/,
    );
    await assert.rejects(
      scalar("select rpc_set_initial_player_ratings($1,$2)", owner.member_id, JSON.stringify({ pace: 5, shooting: 5, passing: 5, defending: 5, physical: 5, hack: 1 })),
      /0 ile 10/,
    );
    await set(owner.member_id);
    const cards = await rows("select * from rpc_get_field_cards($1)", group);
    const k = cards.find(c => c.member_id === keeper);
    assert.equal(k.overall, null);
    assert.equal(k.pace, null);
    assert.equal(k.initial_ratings, null);
    assert.equal(Object.hasOwn(k, "goalkeeping"), false);
    const c = cards.find(c => c.member_id === owner.member_id);
    // Only detailed ballots affect skills. Overall-only votes still count for match form.
    assert.equal(Number(c.overall), 8.4);
    assert.equal(Object.hasOwn(c.initial_ratings, "goalkeeping"), false);
    assert.equal(c.initial_ratings.shooting, 10);

    // Entirely skipped ballot awards no MVP
    const id = await scalar("insert into matches(group_id,title,kickoff_at,status,voting_closes_at) values ($1,'Pazar',now()+interval '45 days','completed',now()+interval '1 day') returning id", group);
    await db.query("insert into match_registrations(match_id,member_id,team) values ($1,$2,'A'),($1,$3,'B'),($1,$4,'B')", [id, owner.member_id, keeper, field]);
    const pending = () => scalar("select rpc_pending_match_rating(array[$1]::uuid[])", group);
    assert.notEqual((await pending())?.id, id);
    await db.query("update matches set score_a=0,score_b=0 where id=$1", [id]);
    assert.equal((await pending()).id, id);
    await assert.rejects(scalar("select rpc_submit_match_ratings($1,$2)", id, JSON.stringify([{ target_member_id: keeper, attributes: scores }])), /saha oyuncularını/);
    for (const i of [0, 3, 4]) {
      await login(i);
      const response = await scalar("select rpc_submit_match_ratings($1,'[]')", id);
      assert.equal(response.auto_revealed, i === 4);
      assert.notEqual((await pending())?.id, id);
    }
    const summary = await scalar("select rpc_get_match_voting_summary($1)", id);
    assert.equal(summary.mvp_member_id, null);
    assert.deepEqual(summary.players, []);
    assert.equal(summary.voters_count, 3);

    // M1: Historical ratings and MVP survive a field player later switching to KL AND a voter leaving
    await login(0);
    const m1Match = await scalar("insert into matches(group_id,title,kickoff_at,status,score_a,score_b,voting_closes_at) values ($1,'M1 Test',now()+interval '50 days','completed',2,1,now()+interval '1 day') returning id", group);
    const m7 = await scalar("select id from group_members where group_id=$1 and user_id=$2", group, users[7]);
    await db.query("insert into match_registrations(match_id,member_id,team) values ($1,$2,'A'),($1,$3,'B')", [m1Match, field, m7]);
    await login(7);
    await scalar("select rpc_submit_match_ratings($1,$2)", m1Match, JSON.stringify([
      { target_member_id: field, is_mvp_vote: true, attributes: { pace: 9, shooting: 9, passing: 9, defending: 9, physical: 9 } },
    ]));
    await login(4);
    await scalar("select rpc_submit_match_ratings($1,'[]')", m1Match);
    // Now user 4 switches primary position to KL, and voter user 7 leaves the group!
    await db.exec("update profiles set positions=array['KL'] where id=auth.uid()");
    await login(7);
    await scalar("select rpc_leave_group($1)", group);
    await login(0);
    const m1Summary = await scalar("select rpc_get_match_voting_summary($1)", m1Match);
    assert.equal(m1Summary.mvp_member_id, field);
    assert.equal(m1Summary.players.length, 1);
    assert.equal(m1Summary.players[0].avg_rating, 9);
    // Restore user 4 to ORT and re-join user 7 for later tests
    await login(4);
    await db.exec("update profiles set positions=array['ORT'] where id=auth.uid()");
    await login(7);
    await scalar("select rpc_bootstrap_or_join_group($1)", invite);
    await login(0);
  });

  await t.test("P1 rpc_merge_guest validates active target, promotes waitlist on conflict and migrates initial ratings", async () => {
    await login(0);
    const mergeMatch = await newMatch("Misafir Birleştirme", 3);
    // Add guest with initial ratings and put them in main
    const added = await scalar("select rpc_add_guest_to_match($1, $2, 'Misafir Ali', 'FOR', 'outfield')", mergeMatch, group);
    const guestId = added.member_id;
    await scalar("select rpc_set_initial_player_ratings($1, $2)", guestId, JSON.stringify({ pace: 7, shooting: 8, passing: 7, defending: 6, physical: 7 }));

    // Fill remaining 5 main spots (users 0..4), then put user 9 (newly joined) and user 5 on waitlist
    await login(9);
    const m9 = (await scalar("select rpc_bootstrap_or_join_group($1)", invite)).member_id;
    for (let i = 0; i < 5; i++) {
      await login(i);
      await scalar("select rpc_join_match($1)", mergeMatch);
    }
    await login(5);
    await scalar("select rpc_join_match($1)", mergeMatch); // waitlist #1
    await login(9);
    await scalar("select rpc_join_match($1)", mergeMatch); // waitlist #2

    // Depart user 7 so we can verify merging into a departed member is rejected
    await login(7);
    const m7 = await scalar("select id from group_members where group_id=$1 and user_id=$2", group, users[7]);
    await scalar("select rpc_leave_group($1)", group);
    await login(0);
    await assert.rejects(scalar("select rpc_merge_guest($1, $2)", guestId, m7), /Hedef kayıtlı üye bulunamadı/);

    // Merge guest (main) into m9 (waitlist #2): guest's conflicting main slot is freed ->
    // user 5 (waitlist #1) MUST be promoted to main in FIFO order, and m9 inherits initial ratings!
    const merged = await scalar("select rpc_merge_guest($1, $2)", guestId, m9);
    assert.equal(merged.merged, true);
    const m5 = await scalar("select id from group_members where group_id=$1 and user_id=$2", group, users[5]);
    assert.equal(await scalar("select status from match_registrations where match_id=$1 and member_id=$2", mergeMatch, m5), "main");
    const cardsAfter = await rows("select * from rpc_get_field_cards($1)", group);
    const targetCard = cardsAfter.find(c => c.member_id === m9);
    assert.equal(Number(targetCard.overall), 7);
    assert.deepEqual(targetCard.initial_ratings, { pace: 7, shooting: 8, passing: 7, defending: 6, physical: 7 });
  });

  await t.test("P0 account deletion protects sole owner, cancels active/locked slots with promotion, resets admin role and preserves GK position", async () => {
    await login(0);
    // Prepare a locked upcoming match where user 8 (promoted to admin) is in main and user 6 is waitlist #1
    const delMatch = await newMatch("Hesap Silme Maçı", 3);
    const m8 = await scalar("select id from group_members where group_id=$1 and user_id=$2", group, users[8]);
    await scalar("select rpc_set_member_role($1, 'admin')", m8);
    // Put users 0,1,2,4,5,8 in main and user 6 on waitlist
    for (const i of [0, 1, 2, 4, 5, 8, 6]) {
      await login(i);
      await scalar("select rpc_join_match($1)", delMatch);
    }
    await login(0);
    await db.query("update matches set status='locked' where id=$1", [delMatch]);

    // Deleting owner of a group with active players MUST fail
    await db.exec("reset role");
    await assert.rejects(db.query("delete from auth.users where id=$1", [users[0]]), /devret/);

    // Delete user 8 (sole owner of their own empty group 'Çarşamba', AND admin + main player in locked match in group 0)
    await db.query("delete from auth.users where id=$1", [users[8]]);

    // Empty group 'Çarşamba' was closed; group 0 remains
    assert.equal(await scalar("select id from groups"), group);
    // User 8's group_member row has user_id=NULL and role reset to 'member' (NOT 'admin'!)
    const m8Row = await rows("select user_id, role from group_members where id=$1", m8);
    assert.deepEqual(m8Row, [{ user_id: null, role: "member" }]);
    // User 8's locked match slot was cancelled and user 6 was promoted to main (ZERO ghost main rows!)
    assert.equal(await scalar("select status from match_registrations where match_id=$1 and member_id=$2", delMatch, m8), "cancelled");
    const m6 = await scalar("select id from group_members where group_id=$1 and user_id=$2", group, users[6]);
    assert.equal(await scalar("select status from match_registrations where match_id=$1 and member_id=$2", delMatch, m6), "main");
    assert.equal(await scalar(`
      select count(*) from match_registrations mr
      join group_members gm on gm.id = mr.member_id
      where mr.match_id = $1 and mr.status in ('main', 'waitlist') and gm.user_id is null and not gm.is_guest
    `, delMatch), 0);

    // Deleting primary GK (user 3) preserves their KL position so rpc_get_field_cards never flips them to 0-rated ORT
    const m3 = await scalar("select id from group_members where group_id=$1 and user_id=$2", group, users[3]);
    await db.query("delete from auth.users where id=$1", [users[3]]);
    await db.exec("set role authenticated");
    await login(0);
    const finalCards = await rows("select * from rpc_get_field_cards($1)", group);
    const deletedKeeper = finalCards.find(c => c.member_id === m3);
    assert.equal(deletedKeeper.primary_position, "KL");
    assert.equal(deletedKeeper.overall, null);
  });
});

test("migration 0019 upgrades existing 1..5 ratings and backfills was_keeper cleanly", async (t) => {
  const db = new PGlite();
  t.after(() => db.close());
  await db.exec(setup);
  const migrationsDir = join(__dirname, "..", "migrations");
  const files = readdirSync(migrationsDir).filter(f => f.endsWith(".sql")).sort();
  for (const file of files.filter(f => f < "0019_")) {
    await db.exec(readFileSync(join(migrationsDir, file), "utf8"));
  }
  const rows = async (sql, ...args) => (await db.query(sql, args)).rows;
  const scalar = async (sql, ...args) => Object.values((await rows(sql, ...args))[0])[0];

  const [u0, u1, u2] = [randomUUID(), randomUUID(), randomUUID()];
  for (const [i, id] of [u0, u1, u2].entries()) {
    await db.query("insert into auth.users (id, email) values ($1, $2)", [id, `up${i}@example.invalid`]);
  }
  await db.exec("set role authenticated");
  const login = id => scalar("select set_config('request.jwt.claim.sub', $1, false)", id);
  await login(u0);
  const owner = await scalar("select rpc_bootstrap_or_join_group(null)");
  const group = owner.group_id;
  await login(u1);
  const m1 = (await scalar("select rpc_bootstrap_or_join_group($1)", owner.invite_code)).member_id;
  await login(u2);
  await db.exec("update profiles set positions=array['KL'] where id=auth.uid()");
  const m2 = (await scalar("select rpc_bootstrap_or_join_group($1)", owner.invite_code)).member_id;

  await login(u0);
  // Seed pre-0019 1..5 initial rating and 1..5 match rating (with legacy goalkeeping key)
  await scalar("select rpc_set_initial_player_ratings($1, $2)", m1, JSON.stringify({ pace: 3, shooting: 4, passing: 5, defending: 2, physical: 3, goalkeeping: 1 }));
  const match = await scalar("insert into matches(group_id,title,kickoff_at,status,score_a,score_b,voting_closes_at) values ($1,'Legacy',now()-interval '2 days','completed',2,1,now()+interval '1 day') returning id", group);
  await db.query("insert into match_registrations(match_id,member_id,team) values ($1,$2,'A'),($1,$3,'A'),($1,$4,'B')", [match, owner.member_id, m1, m2]);
  await scalar("select rpc_submit_match_ratings($1,$2)", match, JSON.stringify([
    { target_member_id: m1, is_mvp_vote: true, attributes: { pace: 4, shooting: 5, passing: 3, defending: 4, physical: 4, goalkeeping: 2 } },
  ]));
  await login(u1);
  await scalar("select rpc_submit_match_ratings($1,'[]')", match);
  await login(u2);
  await scalar("select rpc_submit_match_ratings($1,'[]')", match);

  // Now apply 0019!
  await db.exec("reset role");
  await db.exec(readFileSync(join(migrationsDir, "0019_security_integrity_and_ten_point_ratings.sql"), "utf8"));

  // Verify scaled ratings (x2, 5 keys only) and backfilled was_keeper
  const initAttrs = await scalar("select attributes from abonman_private.initial_player_ratings where member_id=$1", m1);
  assert.deepEqual(initAttrs, { pace: 6, shooting: 8, passing: 10, defending: 4, physical: 6 });
  const matchAttrs = await scalar("select attributes from public.match_ratings where match_id=$1 and target_member_id=$2", match, m1);
  assert.deepEqual(matchAttrs, { pace: 8, shooting: 10, passing: 6, defending: 8, physical: 8 });
  assert.equal(await scalar("select was_keeper from public.match_registrations where match_id=$1 and member_id=$2", match, m2), true);
  assert.equal(await scalar("select was_keeper from public.match_registrations where match_id=$1 and member_id=$2", match, m1), false);

  await db.exec("set role authenticated");
  await login(u0);
  const summary = await scalar("select rpc_get_match_voting_summary($1)", match);
  assert.equal(summary.players[0].avg_rating, 8);
});

test("Sprint 3 (0020): Kaptan Draftı, Tahmin Ligi, Kim Bu?, Gizli Görev, H2H, Wrapped, Badges, Fee, Carpool, Live Score, Polls & Push", async (t) => {
  const db = new PGlite();
  t.after(() => db.close());
  await db.exec(setup);
  const migrationsDir = join(__dirname, "..", "migrations");
  for (const file of readdirSync(migrationsDir).filter(f => f.endsWith(".sql")).sort()) {
    await db.exec(readFileSync(join(migrationsDir, file), "utf8"));
  }
  const rows = async (sql, ...args) => (await db.query(sql, args)).rows;
  const scalar = async (sql, ...args) => {
    const r = await rows(sql, ...args);
    assert.equal(r.length, 1, sql);
    return Object.values(r[0])[0];
  };

  const users = Array.from({ length: 6 }, () => randomUUID());
  for (const [i, id] of users.entries()) {
    await db.query("insert into auth.users (id, email) values ($1, $2)", [id, `s3_${i}@example.invalid`]);
  }
  await db.exec("set role authenticated");
  const login = i => scalar("select set_config('request.jwt.claim.sub', $1, false)", users[i]);

  await login(0);
  const owner = await scalar("select rpc_bootstrap_or_join_group(null)");
  const group = owner.group_id;
  const invite = owner.invite_code;
  const members = [owner.member_id];
  const positions = [["FOR"], ["ORT"], ["DEF"], ["KL"], ["ORT"], ["FOR"]];
  for (let i = 0; i < 6; i++) {
    await login(i);
    await db.query("update profiles set display_name=$1, positions=$2, shirt_number=$3, player_setup_complete=true where id=auth.uid()",
      [`Oyuncu ${i}`, positions[i], 10 + i]);
    if (i > 0) {
      members.push((await scalar("select rpc_bootstrap_or_join_group($1)", invite)).member_id);
    }
  }
  await login(0);
  const venue = await scalar(
    "insert into venues (group_id, name, latitude, longitude) values ($1, 'Saha 1', 41.0082, 28.9784) returning id",
    group,
  );
  assert.equal(Number(await scalar("select latitude from venues where id=$1", venue)), 41.0082);

  const s3Match = await scalar(`
    insert into matches (group_id, created_by, venue_id, title, kickoff_at, players_per_side)
    values ($1, $2, $3, 'Sprint 3 Maçı', now() + interval '2 days', 3) returning id
  `, group, members[0], venue);
  for (let i = 0; i < 6; i++) {
    await login(i);
    await scalar("select rpc_join_match($1)", s3Match);
  }

  await t.test("Kaptan Draftı: snake order (A,B,B,A), turn enforcement, auto-pick & cancel", async () => {
    await login(0);
    // Start and cancel once to verify rpc_cancel_captain_draft
    const started0 = await scalar("select rpc_start_captain_draft($1, $2, $3, 20)", s3Match, members[0], members[1]);
    assert.equal(started0.status, "active");
    assert.equal(started0.turn_team, "A");
    assert.equal(started0.remaining_count, 4);
    const cancelled = await scalar("select rpc_cancel_captain_draft($1)", s3Match);
    assert.equal(cancelled.status, "cancelled");

    // Start real draft: captain A = members[0], captain B = members[1]
    const started = await scalar("select rpc_start_captain_draft($1, $2, $3, 20)", s3Match, members[0], members[1]);
    assert.equal(started.turn_team, "A");

    // Captain B cannot pick on Captain A's turn
    await login(1);
    await assert.rejects(scalar("select rpc_draft_pick($1, $2, false)", s3Match, members[2]), /diğer kaptanda/);

    // Pick 0 (A): picks members[2] -> next turn B
    await login(0);
    const p0 = await scalar("select rpc_draft_pick($1, $2, false)", s3Match, members[2]);
    assert.equal(p0.turn_team, "B");
    assert.equal(p0.pick_index, 1);

    // Pick 1 (B): picks members[3] -> snake stays B!
    await login(1);
    const p1 = await scalar("select rpc_draft_pick($1, $2, false)", s3Match, members[3]);
    assert.equal(p1.turn_team, "B");
    assert.equal(p1.pick_index, 2);

    // Pick 2 (B): picks members[4] -> next turn A
    const p2 = await scalar("select rpc_draft_pick($1, $2, false)", s3Match, members[4]);
    assert.equal(p2.turn_team, "A");
    assert.equal(p2.pick_index, 3);

    // Pick 3 (A): auto-pick (null member_id) picks last remaining members[5] -> draft completes & teams_ready!
    await login(0);
    const p3 = await scalar("select rpc_draft_pick($1, null, true)", s3Match);
    assert.equal(p3.status, "completed");
    assert.equal(p3.picked_member_id, members[5]);
    assert.equal(p3.remaining_count, 0);
    assert.equal(await scalar("select status from matches where id=$1", s3Match), "teams_ready");
  });

  await t.test("Taktik Tahtası+, Saha Hesabı, Yol Üstü (Carpool), Saat Anketi & Push Tokens", async () => {
    await login(0);
    const tactics = await scalar("select rpc_save_match_tactics($1, 'Önde baskı', 'Kontra atak', '1-2-1', '1-1-2')", s3Match);
    assert.equal(tactics.team_a_note, "Önde baskı");
    assert.equal(tactics.team_b_formation, "1-1-2");

    // Fee split: 1500 TL with GK exempt (members[3] is KL -> 5 paying players -> 300 TL each)
    const fee = await scalar("select rpc_set_match_fee($1, 1500, true)", s3Match);
    assert.equal(fee.paying_count, 5);
    assert.equal(Number(fee.per_player_fee), 300);
    const paid = await scalar("select rpc_toggle_fee_paid($1, $2, true)", s3Match, members[0]);
    assert.equal(paid.fee_paid, true);
    assert.ok(paid.fee_paid_at);

    // Carpool
    const car = await scalar("select rpc_upsert_carpool($1, 'Kadıköy', 1, 'Rıhtım önü')", s3Match);
    assert.equal(car.total_seats, 1);
    await assert.rejects(scalar("select rpc_toggle_carpool_seat($1)", car.id), /Kendi aracında/);
    await login(1);
    const joinedCar = await scalar("select rpc_toggle_carpool_seat($1)", car.id);
    assert.equal(joinedCar.joined, true);
    assert.equal(joinedCar.occupied_seats, 1);
    await login(2);
    await assert.rejects(scalar("select rpc_toggle_carpool_seat($1)", car.id), /boş koltuk/);
    await login(1);
    const leftCar = await scalar("select rpc_toggle_carpool_seat($1)", car.id);
    assert.equal(leftCar.joined, false);
    await login(0);
    const delCar = await scalar("select rpc_delete_carpool($1)", car.id);
    assert.equal(delCar.deleted, true);

    // Availability poll
    const poll = await scalar("select rpc_create_match_poll($1, 'Hangi saat?', $2::jsonb)", group, JSON.stringify([
      { label: "Salı 21:00" },
      { label: "Çarşamba 22:00" },
    ]));
    assert.equal(poll.options.length, 2);
    await login(1);
    const v1 = await scalar("select rpc_toggle_poll_vote($1)", poll.options[0].id);
    assert.equal(v1.voted, true);
    assert.equal(v1.vote_count, 1);
    await login(0);
    const closedPoll = await scalar("select rpc_close_match_poll($1, $2)", poll.poll_id, s3Match);
    assert.equal(closedPoll.status, "closed");
    await login(1);
    await assert.rejects(scalar("select rpc_toggle_poll_vote($1)", poll.options[0].id), /kapalı/);

    // Push token registration & outbox isolation
    const tok = await scalar("select rpc_register_push_token('android', 'fcm-token-1234567890', 'pixel-9')");
    assert.equal(tok.registered, true);
    await assert.rejects(rows("select * from notification_outbox"), /permission denied/);
  });

  await t.test("Maç İddiası (Tahmin Ligi), Gizli Görev, Kenardan Canlı Skor & auto-scoring on finalize", async () => {
    // Draw secret missions before kickoff (field player & keeper, including 1 reroll)
    await login(0);
    const m0Init = await scalar("select rpc_draw_match_mission($1, false)", s3Match);
    const m0Reroll = await scalar("select rpc_draw_match_mission($1, true)", s3Match);
    assert.equal(m0Reroll.rerolled, true);
    assert.notEqual(m0Reroll.mission_code, m0Init.mission_code);
    await assert.rejects(scalar("select rpc_draw_match_mission($1, true)", s3Match), /zaten kullandın/);

    // Keeper mission & reroll test (verifies OR/AND SQL precedence!)
    await login(3);
    const m3Init = await scalar("select rpc_draw_match_mission($1, false)", s3Match);
    assert.ok(m3Init.mission_code.startsWith("gk_"));
    const m3Reroll = await scalar("select rpc_draw_match_mission($1, true)", s3Match);
    assert.ok(m3Reroll.mission_code.startsWith("gk_"));
    assert.notEqual(m3Reroll.mission_code, m3Init.mission_code);

    // Predictions before kickoff: user 0 predicts exact 3-1 + MVP members[0] + top scorer members[0]
    await login(0);
    await scalar("select rpc_upsert_match_prediction($1, 3, 1, $2, $2)", s3Match, members[0]);
    await login(1);
    // Before kickoff, user 1 cannot see user 0's prediction via RLS
    assert.equal(await scalar("select count(*) from match_predictions where match_id=$1", s3Match), 0);
    await scalar("select rpc_upsert_match_prediction($1, 2, 0, null, null)", s3Match); // winner + diff = 3p
    await login(2);
    await scalar("select rpc_upsert_match_prediction($1, 4, 3, null, null)", s3Match); // winner only = 2p

    // Live sideline score + undo
    await login(0);
    const g1 = await scalar("select rpc_record_live_goal($1, 'A', $2, $3, 12)", s3Match, members[0], members[2]);
    assert.equal(g1.score_a, 1);
    assert.equal(g1.score_b, 0);
    await scalar("select rpc_record_live_goal($1, 'A', $2, null, 25)", s3Match, members[0]);
    await scalar("select rpc_record_live_goal($1, 'A', $2, null, 38)", s3Match, members[0]); // hat-trick!
    await scalar("select rpc_record_live_goal($1, 'B', $2, null, 42)", s3Match, members[1]);
    await scalar("select rpc_record_live_goal($1, 'B', null, null, 44)", s3Match); // unknown scorer
    const undone = await scalar("select rpc_undo_last_live_goal($1)", s3Match);
    assert.equal(undone.score_a, 3);
    assert.equal(undone.score_b, 1);

    // Complete match & vote so members[0] wins MVP -> triggers auto-scoring of predictions & missions!
    await scalar("select rpc_complete_match($1, 3, 1)", s3Match);
    await login(1);
    // After completion, user 1 CAN see all 3 predictions via RLS
    assert.equal(await scalar("select count(*) from match_predictions where match_id=$1", s3Match), 3);
    await scalar("select rpc_submit_match_ratings($1, $2::jsonb)", s3Match, JSON.stringify([
      { target_member_id: members[0], is_mvp_vote: true, attributes: { pace: 9, shooting: 10, passing: 9, defending: 8, physical: 9 } },
    ]));
    await login(0);
    await scalar("select rpc_finalize_match_voting($1)", s3Match);

    const predBoard = await scalar("select rpc_get_prediction_leaderboard($1)", group);
    const p0Score = predBoard.leaders.find(l => l.member_id === members[0]);
    const p1Score = predBoard.leaders.find(l => l.member_id === members[1]);
    const p2Score = predBoard.leaders.find(l => l.member_id === members[2]);
    assert.equal(p0Score.total_points, 10); // 5 exact + 3 MVP + 2 top scorer
    assert.equal(p1Score.total_points, 3);  // 3 winner+diff
    assert.equal(p2Score.total_points, 2);  // 2 winner only

    // Missions evaluated & revealed after voting finalized
    await login(1);
    const missions = await rows("select member_id, status from match_missions where match_id=$1", s3Match);
    assert.equal(missions.length, 2);
    assert.ok(missions.every(m => m.status === "achieved" || m.status === "missed"));
  });

  await t.test("Kim Bu? (spoiler-free), Hangisi Daha Yüksek?, H2H, Rivalries, Wrapped & Badges", async () => {
    await login(0);
    const st0 = await scalar("select rpc_kim_bu_status($1, '2026-W50')", group);
    assert.equal(st0.attempts, 0);
    assert.equal(st0.target, null);

    // Guess players until solved or exhausted (max 6 active players so guaranteed to solve within 6!)
    let finalRes = null;
    for (const mid of members) {
      const res = await scalar("select rpc_kim_bu_guess($1, '2026-W50', $2)", group, mid);
      finalRes = res;
      if (res.finished) break;
      assert.equal(res.target, null); // MUST NOT spoil target before finished!
    }
    assert.equal(finalRes.won, true);
    assert.ok(finalRes.target.member_id);
    assert.ok(finalRes.score >= 10);

    // Other member cannot see user 0's Kim Bu guesses directly via RLS
    await login(1);
    assert.equal(await scalar("select count(*) from minigame_results where group_id=$1", group), 0);

    // Hangisi Daha Yüksek? score submission & leaderboard
    await assert.rejects(scalar("select rpc_submit_minigame_score($1, 'kim_bu', '2026-W50', 999)", group), /doğrudan gönderilemez/);
    const hy1 = await scalar("select rpc_submit_minigame_score($1, 'hangisi_yuksek', '2026-W50', 7)", group);
    assert.equal(hy1.best_score, 7);
    assert.equal(hy1.is_new_best, true);
    const hy2 = await scalar("select rpc_submit_minigame_score($1, 'hangisi_yuksek', '2026-W50', 4)", group);
    assert.equal(hy2.best_score, 7);
    assert.equal(hy2.is_new_best, false);
    const hyBoard = await scalar("select rpc_get_minigame_leaderboard($1, 'hangisi_yuksek')", group);
    assert.equal(hyBoard.leaders[0].best_score, 7);

    // Add a 2nd completed match so H2H & rivalries have >=2 matches
    await login(0);
    const m2 = await scalar("insert into matches (group_id, created_by, title, kickoff_at, players_per_side, status, score_a, score_b) values ($1,$2,'Rövanş',now()-interval '1 day',3,'completed',2,0) returning id", group, members[0]);
    await db.query("insert into match_registrations (match_id, member_id, team) values ($1,$2,'A'),($1,$3,'A'),($1,$4,'B')", [m2, members[0], members[2], members[1]]);

    const h2h = await scalar("select rpc_get_h2h_stats($1, $2, $3)", group, members[0], members[2]);
    assert.equal(h2h.together.matches, 2);
    assert.equal(h2h.together.wins, 2);

    const h2hOpp = await scalar("select rpc_get_h2h_stats($1, $2, $3)", group, members[0], members[1]);
    assert.equal(h2hOpp.against.matches, 2);
    assert.equal(h2hOpp.against.a_wins, 2);

    const rivalries = await scalar("select rpc_get_player_rivalries($1, $2)", group, members[0]);
    assert.equal(rivalries.best_partner.member_id, members[2]);
    assert.equal(rivalries.favorite_opponent.member_id, members[1]);

    const wrapped = await scalar("select rpc_get_season_wrapped($1)", group);
    assert.equal(wrapped.group_summary.total_matches, 2);
    assert.equal(wrapped.group_summary.top_scorer.member_id, members[0]);
    assert.equal(wrapped.personal.member_id, members[0]);

    const badges = await scalar("select rpc_get_player_badges($1, $2)", group, members[0]);
    assert.equal(badges.streaks.current_win, 2);
    assert.equal(badges.badges.find(b => b.code === "hat_trick").earned, true);
  });
});
