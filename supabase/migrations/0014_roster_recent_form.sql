-- Take the last three appearances first. A pending ballot must not pull an
-- older performance into the average or reveal scores before voting closes.
create function public.rpc_get_roster_form(p_group_id uuid)
returns table (
  member_id uuid, is_guest boolean, role text, display_name text, username text,
  avatar_url text, shirt_number integer, positions text[],
  recent_form text[], avg_rating numeric
)
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not public.is_group_member(p_group_id) then
    raise exception 'Bu gruba üye değilsiniz.';
  end if;

  return query
  with appearances as (
    select r.member_id as player, m.id as fixture,
      row_number() over (
        partition by r.member_id order by m.kickoff_at desc, m.id
      ) as recency,
      case
        when m.score_a is null or m.score_b is null or r.team is null then '—'
        when m.score_a = m.score_b then 'B'
        when (r.team = 'A') = (m.score_a > m.score_b) then 'G'
        else 'M'
      end as result
    from public.matches m
    join public.match_registrations r on r.match_id = m.id and r.group_id = m.group_id
    where m.group_id = p_group_id and m.status = 'completed' and r.status = 'main'
  ), last_three as materialized (
    select * from appearances where recency <= 3
  ), per_match as (
    select a.player, a.fixture,
      avg(case when v.attributes is null then v.score / 2
        else ((v.attributes ->> 'pace')::numeric + (v.attributes ->> 'shooting')::numeric
            + (v.attributes ->> 'passing')::numeric + (v.attributes ->> 'defending')::numeric
            + (v.attributes ->> 'physical')::numeric + (v.attributes ->> 'goalkeeping')::numeric) / 6
        end) as stars
    from last_three a
    join abonman_private.revealed_match_ratings v
      on v.group_id = p_group_id and v.match_id = a.fixture and v.target_member_id = a.player
    group by a.player, a.fixture
  ), form as (
    select a.player, array_agg(a.result order by a.recency desc) as results,
           round(avg(p.stars), 2) as average
    from last_three a
    left join per_match p on p.player = a.player and p.fixture = a.fixture
    group by a.player
  )
  select gm.id, gm.is_guest, gm.role, coalesce(pr.display_name, gm.guest_name, 'Oyuncu'),
         pr.username, pr.avatar_url, pr.shirt_number,
         coalesce(pr.positions, array[coalesce(gm.guest_position, 'ORT')]),
         coalesce(f.results, array[]::text[]), f.average
  from public.group_members gm
  left join public.profiles pr on pr.id = gm.user_id
  left join form f on f.player = gm.id
  where gm.group_id = p_group_id and gm.merged_into_member_id is null;
end;
$$;

revoke all on function public.rpc_get_roster_form(uuid) from public, anon;
grant execute on function public.rpc_get_roster_form(uuid) to authenticated;
