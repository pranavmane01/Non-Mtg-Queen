create or replace function public.bootstrap_first_admin(p_user_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_email text;
  v_claimed_user_id uuid;
  v_admin_count integer;
  v_updated_rows integer;
begin
  perform pg_advisory_xact_lock(hashtext('non-mtg-queen-first-admin'));

  select u.email
  into v_email
  from auth.users u
  where u.id = p_user_id
    and u.email_confirmed_at is not null
  for update;
  if not found or v_email is null then
    raise exception 'A verified allowlisted account is required for administrator setup';
  end if;

  select a.claimed_user_id
  into v_claimed_user_id
  from public.admin_email_allowlist a
  where a.email = lower(btrim(v_email))
  for update;
  if not found then
    raise exception 'This verified email is not on the administrator allowlist';
  end if;
  if v_claimed_user_id is not null then
    raise exception 'This allowlist entry has already been used for administrator setup';
  end if;

  if not exists (
    select 1
    from public.profiles p
    where p.id = p_user_id
      and p.role = 'member'
      and lower(btrim(p.email)) = lower(btrim(v_email))
  ) then
    raise exception 'The verified member profile was not found or cannot be bootstrapped';
  end if;

  select count(*) into v_admin_count
  from public.profiles p
  where p.role = 'admin';
  if v_admin_count >= 2 then
    raise exception 'The maximum number of administrators is already configured';
  end if;

  update public.admin_email_allowlist
  set claimed_user_id = p_user_id,
      claimed_at = now()
  where email = lower(btrim(v_email))
    and claimed_user_id is null;
  if not found then
    raise exception 'This allowlist entry has already been used for administrator setup';
  end if;

  execute 'alter table public.profiles disable trigger profiles_protect_fields';
  update public.profiles
  set role = 'admin'
  where id = p_user_id
    and role = 'member'
    and lower(btrim(email)) = lower(btrim(v_email));
  get diagnostics v_updated_rows = row_count;
  execute 'alter table public.profiles enable trigger profiles_protect_fields';

  if v_updated_rows <> 1 then
    raise exception 'The verified member profile was not found or cannot be bootstrapped';
  end if;
end;
$$;

revoke all on function public.bootstrap_first_admin(uuid)
  from public, anon, authenticated;
grant execute on function public.bootstrap_first_admin(uuid) to service_role;
