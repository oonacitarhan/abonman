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

  const users = Array.from({ length: 9 }, () => randomUUID());
  for (const [i, id] of users.entries()) {
    await db.query("insert into auth.users (id, email) values ($1, $2)", [id, `test${i}@example.invalid`]);
  }
  await db.exec("set role authenticated");
  const login = i => scalar("select set_config('request.jwt.claim.sub', $1, false)", users[i]);
  await login(0);
  const owner = await scalar("select rpc_bootstrap_or_join_group(null)");
  const group = owner.group_id;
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
  const invite = await scalar("select invite_code from groups where id=$1", group);
  await t.test("an account can complete setup before joining its first group", async () => {
    await login(1);
    assert.equal(await scalar("select count(*) from group_members"), 0);
    assert.equal(await scalar("select count(*) from profiles"), 1);
    await db.exec(`
      update profiles set positions = array['FOR'], dominant_foot='Sağ',
        shirt_number=10, player_setup_complete=true where id=auth.uid()
    `);
    assert.equal(await scalar("select player_setup_complete from profiles where id=auth.uid()"), true);
    assert.equal((await scalar("select rpc_bootstrap_or_join_group($1)", invite)).group_id, group);
    assert.equal(await scalar("select shirt_number from profiles where id=auth.uid()"), 10);
    assert.equal(await scalar("select player_setup_complete from profiles where id=auth.uid()"), true);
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

  await t.test("publish teams, record totals and count optional ballots from field players and keepers", async () => {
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
    await db.query(`
      update matches set status='completed', score_a=3, score_b=2,
      voting_closes_at=now()+interval '1 day' where id=$1
    `, [match]);

    const pending = () => scalar("select rpc_pending_match_rating(array[$1]::uuid[])", group);
    const totals = changes => scalar("select rpc_save_match_totals($1,$2,$3)", group, match, JSON.stringify(changes));
    const changes = [
      { member_id: participants[2].member_id, team: "A", old_goals: 0, old_assists: 0, goals: 2, assists: 0 },
      { member_id: participants[4].member_id, team: "A", old_goals: 0, old_assists: 0, goals: 0, assists: 2 },
    ];
    await totals(changes);
    const eventCounts = () => rows("select count(scorer_member_id) as goals,count(assist_member_id) as assists from match_goals where match_id=$1",match);
    assert.deepEqual(await eventCounts(), [{goals:2, assists:2}]);
    await assert.rejects(totals([{...changes[0],old_goals:2,goals:1},changes[1]]), /değişti/);
    await assert.rejects(totals([{...changes[0],team:"B"}]), /kadro/);
    assert.deepEqual(await eventCounts(), [{goals:2, assists:2}]);
    await totals([{...changes[1], old_assists:2, assists:1}]);
    assert.deepEqual(await eventCounts(), [{goals:2, assists:1}]);
    await login(1);
    assert.equal(await pending(), null);
    await assert.rejects(totals(changes), /yöneticiler/);
    for (const [i, voter] of participants.entries()) {
      await login(users.indexOf(voter.user_id));
      const ratings = participants.filter(r => r.id !== voter.id && r.slot_type !== 'gk').map((r, j) => ({
        target_member_id: r.member_id, is_mvp_vote: j === 0,
        attributes: { pace: 4, shooting: 5, passing: 3, defending: 5, physical: 4 },
      }));
      const vote = ballot => scalar("select rpc_submit_match_ratings($1,$2)", match, JSON.stringify(ballot));
      assert.equal((await pending()).id, match);
      const one = {...ratings[0], is_mvp_vote:false};
      const keeper = participants.find(p=>p.slot_type==="gk" && p.id!==voter.id);
      await assert.rejects(vote([{...one,target_member_id:keeper.member_id}]), /saha oyuncularını/);
      await assert.rejects(vote([{...one,target_member_id:voter.member_id}]), /Kendinize/);
      await assert.rejects(vote([one,one]), /bir kez/);
      await assert.rejects(vote([ratings[0],{...ratings[1],is_mvp_vote:true}]), /en fazla/);
      await assert.rejects(vote([{...one, attributes:{pace:3}}]), /Beş/);
      if (i === 0) {
        await vote([one]);
        await vote([]);
        assert.equal(await scalar("select count(*) from match_ratings where match_id=$1",match),0);
        assert.equal(await pending(),null);
      }
      const result = await vote(i===1 ? [] : i===0 ? [one] : ratings);
      assert.equal(result.saved_count, i===1 ? 0 : i===0 ? 1 : ratings.length);
      assert.equal(result.voters_count, i+1);
      assert.equal(await pending(),null);
      const summary = await scalar("select rpc_get_match_voting_summary($1)", match);
      assert.equal(summary.has_caller_voted, true);
      if(i<participants.length-1) assert.equal(summary.players.length,0);
      else {
        assert.equal(summary.players.length,4);
        for(const p of summary.players) assert.equal(p.avg_rating,8.4);
      }
      assert.equal(result.auto_revealed, i === participants.length - 1);
    }
    const board = await scalar("select rpc_get_leaderboard($1)", group);
    assert.equal(board.completed_matches_count, 1);
    assert.equal(board.players.find(p=>p.member_id===changes[0].member_id).goals,2);
    assert.equal(board.players.find(p=>p.member_id===changes[1].member_id).assists,1);
    const form = await rows("select * from rpc_get_roster_form($1)",group);
    for (const player of participants) {
      const f = form.find(p=>p.member_id===player.member_id);
      if(player.slot_type==="gk") assert.equal(f.avg_rating,null);
      else assert.equal(Number(f.avg_rating),4.2);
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
    await assert.rejects(scalar("select rpc_save_match_totals($1,$2,'[]'::jsonb)", second.group_id, match),/istatistikleri/);
    const other = await scalar("select rpc_bootstrap_or_join_group($1)", invite);
    assert.equal(other.group_id, group);
    assert.equal(other.role, "member");
    assert.equal(await scalar("select count(*) from groups"), 2);
    assert.equal(await scalar("select count(*) from matches"), 1);
    assert.equal(await scalar("select is_group_admin($1)", group), false);
    assert.equal(await scalar("select is_group_admin($1)", second.group_id), true);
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
      assert.equal(cancel.promoted_user_id, users[6+i]);
      assert.equal(cancel.waitlist_remaining, 1-i);
    }
    assert.equal(await scalar(
      "select count(*) from match_registrations where match_id=$1 and status='main'", next
    ), 6);
  });

  const newMatch = (title, side, quota = false) => {
    return scalar(`
      insert into matches (group_id, created_by, title, kickoff_at, players_per_side, gk_quota_enabled, gk_quota_count)
      values ($1, $2, $3, now() + interval '2 days', $4, $5, 1) returning id
    `, group, owner.member_id, title, side, quota);
  };
  const queue = id => rows(`
    select g.user_id, r.status, r.waitlist_position from match_registrations r
    join group_members g on g.id=r.member_id where r.match_id=$1 order by r.queue_order
  `, id);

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

  await t.test("roster averages only revealed scores in the last three appearances", async () => {
    await db.exec("reset role");
    const members = await rows("select id from group_members where group_id=$1 and user_id<>$2 order by id limit 2", group, users[0]);
    // Four appearances, a newer waitlist slot and a match still open.
    // Only the middle two ratings (3 and 5) should count, despite differing vote totals.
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
        values ($1,$2,$3,$4)`, [id,owner.member_id,team,team ? "main" : "waitlist"]);
      if (score === null) continue;
      for (const voter of members.slice(0, i === 1 ? 2 : 1)) {
        await db.query("insert into match_registrations(match_id,member_id,team) values ($1,$2,'A')", [id,voter.id]);
        await db.query(`insert into match_ratings(match_id,target_member_id,voter_member_id,score)
          values ($1,$2,$3,$4)`, [id,owner.member_id,voter.id,score]);
      }
    }
    await db.exec("set role authenticated");
    await login(0);
    const result = await rows("select * from rpc_get_roster_form($1) where member_id=$2", group, owner.member_id);
    assert.deepEqual(result[0].recent_form, ["G","B","M"]);
    assert.equal(Number(result[0].avg_rating), 4);
  });

  await t.test("leaving releases places and revokes access, rejoining restores history only", async () => {
    await login(0);
    const side = await scalar("select rpc_create_group('Akşam Ekibi')");
    const gid = side.group_id;
    const code = await scalar("select invite_code from groups where id=$1", gid);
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

  await t.test("independent counters preserve existing linked goals, reject stale edits and respect the assist toggle", async () => {
    await login(0);
    const id = await scalar("insert into matches(group_id,title,kickoff_at) values ($1,'Goller',now()+interval '1 day') returning id",group);
    const second = await scalar("select id from group_members where user_id=$1 and group_id=$2",users[3],group);
    await db.query("insert into match_registrations(match_id,member_id,team) values ($1,$2,'A'),($1,$3,'A')",[id,owner.member_id,second]);
    const pair = await scalar("insert into match_goals(match_id,team,scorer_member_id,assist_member_id) values ($1,'A',$2,$3) returning id",id,owner.member_id,second);
    const update = changes => scalar("select rpc_save_match_totals($1,$2,$3)",group,id,JSON.stringify(changes));
    const scorer = {member_id:owner.member_id,team:'A',goals:2,assists:0,old_goals:1,old_assists:0};
    await update([scorer]);
    await assert.rejects(update([scorer]),/değişti/);
    assert.equal(await scalar("select assist_member_id from match_goals where id=$1",pair),second);
    await update([{...scorer,old_goals:2,goals:0}]);
    assert.equal(await scalar("select scorer_member_id from match_goals where id=$1",pair),null);
    assert.equal(await scalar("select assist_member_id from match_goals where id=$1",pair),second);
    const helper = {member_id:second,team:'A',goals:0,assists:0,old_goals:0,old_assists:1};
    const settings = await scalar("select settings from groups where id=$1",group);
    await db.query("update groups set settings=jsonb_set(settings,'{feature_toggles,assists}','false') where id=$1",[group]);
    await assert.rejects(update([helper]),/asist kaydı kapalı/);
    await db.query("update groups set settings=$2 where id=$1",[group,JSON.stringify(settings)]);
    await update([helper]);
    assert.equal(await scalar("select count(*) from match_goals where match_id=$1",id),0);
  });

  await t.test("primary keepers have no skills and an entirely skipped ballot awards no MVP",async()=>{
    await login(3);
    await db.exec("update profiles set positions=array['KL','DEF'] where id=auth.uid()");
    await login(0);
    const keeper = await scalar("select id from group_members where group_id=$1 and user_id=$2",group,users[3]);
    const field = await scalar("select id from group_members where group_id=$1 and user_id=$2",group,users[4]);
    const stars = {pace:4,shooting:5,passing:3,defending:5,physical:4,goalkeeping:1};
    const set = who => scalar("select rpc_set_initial_player_ratings($1,$2)",who,JSON.stringify(stars));
    await assert.rejects(set(keeper), /Kalecilere/);
    await set(owner.member_id);
    const cards = await rows("select * from rpc_get_field_cards($1)",group);
    const k = cards.find(c=>c.member_id===keeper);
    assert.equal(k.overall,null);
    assert.equal(k.pace,null);
    assert.equal(k.initial_ratings,null);
    assert.equal(Object.hasOwn(k,'goalkeeping'),false);
    const c = cards.find(c=>c.member_id===owner.member_id);
    assert.equal(Number(c.overall),4.2);
    assert.equal(Object.hasOwn(c.initial_ratings,'goalkeeping'),false);
    const id = await scalar("insert into matches(group_id,title,kickoff_at,status,voting_closes_at) values ($1,'Pazar',now()+interval '45 days','completed',now()+interval '1 day') returning id",group);
    await db.query("insert into match_registrations(match_id,member_id,team) values ($1,$2,'A'),($1,$3,'B'),($1,$4,'B')",[id,owner.member_id,keeper,field]);
    const pending = () => scalar("select rpc_pending_match_rating(array[$1]::uuid[])", group);
    assert.notEqual((await pending())?.id,id);
    await db.query("update matches set score_a=0,score_b=0 where id=$1",[id]);
    assert.equal((await pending()).id,id);
    await assert.rejects(scalar("select rpc_submit_match_ratings($1,$2)",id,JSON.stringify([{target_member_id:keeper,attributes:stars}])),/saha oyuncularını/);
    for(const i of [0,3,4]) {
      await login(i);
      const response=await scalar("select rpc_submit_match_ratings($1,'[]')",id);
      assert.equal(response.auto_revealed,i===4);
      assert.notEqual((await pending())?.id,id);
    }
    const summary=await scalar("select rpc_get_match_voting_summary($1)",id);
    assert.equal(summary.mvp_member_id,null);
    assert.deepEqual(summary.players,[]);
    assert.equal(summary.voters_count,3);
    await login(0);
  });

  await t.test("account closure protects the last owner of a group with players", async () => {
    await db.exec("reset role");
    await assert.rejects(db.query("delete from auth.users where id=$1", [users[0]]), /devret/);
    await db.query("delete from auth.users where id=$1", [users[8]]);
    assert.equal(await scalar("select id from groups"), group);
    assert.equal(await scalar("select count(*) from group_members where group_id=$1 and user_id is null", group), 1);
  });
});
