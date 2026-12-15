-- Create an independent group and its first season in one transaction.
create function public.rpc_create_group(p_name text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  uid uuid := auth.uid();
  gid uuid;
  mid uuid;
  today date := (now() at time zone 'Europe/Istanbul')::date;
begin
  if uid is null then raise exception 'Önce giriş yap.'; end if;
  if coalesce(length(trim(p_name)),0) not between 2 and 48 then
    raise exception 'Grup adı 2–48 karakter olmalı.';
  end if;
  insert into public.groups(name,slug) values(trim(p_name),gen_random_uuid()::text)
    returning id into gid;
  insert into public.group_members(group_id,user_id,role) values(gid,uid,'owner')
    returning id into mid;
  insert into public.seasons(group_id,name,start_date,is_active)
    values(gid,to_char(today,'YYYY') || ' Sezonu',today,true);
  return jsonb_build_object('group_id',gid,'member_id',mid,'role','owner','status','bootstrapped_owner');
end;
$$;
revoke all on function public.rpc_create_group(text) from public,anon;
grant execute on function public.rpc_create_group(text) to authenticated;

-- Public mobile auth endpoints cannot rely on a shared secret in the APK.
-- Store one-way fingerprints for short windows, never credentials.
create table abonman_private.auth_windows (
  fingerprint bytea primary key,
  started timestamptz not null,
  attempts int not null
);
revoke all on abonman_private.auth_windows from public,anon,authenticated;
create function public.rpc_mobile_auth_limit(p_key text, p_limit int)
returns boolean language plpgsql security definer set search_path='' as $$
declare
  count_now int;
begin
  delete from abonman_private.auth_windows where started < now() - interval '10 minutes';
  insert into abonman_private.auth_windows as w values (sha256(convert_to(p_key,'UTF8')),now(),1)
    on conflict(fingerprint) do update set attempts=w.attempts+1 returning attempts into count_now;
  return count_now <= p_limit;
end;
$$;
revoke all on function public.rpc_mobile_auth_limit(text,int) from public,anon,authenticated;
grant execute on function public.rpc_mobile_auth_limit(text,int) to service_role;

-- A departing owner must transfer active groups. Close groups with no other
-- registered players. Other matches retain the anonymous member row via SET NULL.
create function abonman_private.close_empty_groups()
returns trigger language plpgsql security definer set search_path='' as $$
declare gid uuid;
begin
  for gid in select group_id from public.group_members
      where user_id=old.id and role='owner' loop
    perform 1 from public.groups where id=gid for update;
    if exists(select 1 from public.group_members where group_id=gid and user_id<>old.id
      and merged_into_member_id is null) then
      raise exception 'Hesabını silmeden önce grubu başka bir üyeye devret.';
    end if;
    delete from public.groups where id=gid;
  end loop;
  return old;
end;
$$;
revoke all on function abonman_private.close_empty_groups() from public,anon,authenticated;
create trigger trg_abonman_close_empty_groups before delete on public.profiles
for each row execute function abonman_private.close_empty_groups();
