-- Lighthouse Fund update, 27 Nov 2026: members can agree again when the charter changes.
-- The charter now has selling rules (review at -7%, stop-loss at -12%), version 2026-12.
-- Run once in the Supabase SQL editor. Safe to run again.

create or replace function public.protect_profile_role()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is not null and coalesce(public.current_role_name(), 'viewer') <> 'admin' then
    if new.role is distinct from old.role then
      raise exception 'Only a fund manager can change roles';
    end if;
    if new.email is distinct from old.email then
      raise exception 'Change your email from the profile page';
    end if;
    if new.title is distinct from old.title then
      raise exception 'Only a fund manager can change job titles';
    end if;
  end if;

  -- The agreement date is set by the database and cannot be changed or removed afterwards.
  if auth.uid() is not null and new.charter_agreed_at is distinct from old.charter_agreed_at then
    -- A member may agree for the first time, or agree again to a newer charter version.
    if new.id = auth.uid() and (old.charter_agreed_at is null or new.charter_version is distinct from old.charter_version) then
      new.charter_agreed_at := now();
      new.charter_version := left(new.charter_version, 20);
    else
      new.charter_agreed_at := old.charter_agreed_at;
      new.charter_version := old.charter_version;
    end if;
  end if;

  new.title := left(nullif(btrim(new.title), ''), 40);
  new.display_name := left(nullif(btrim(new.display_name), ''), 60);
  if new.display_name is null then
    new.display_name := old.display_name;
  end if;
  return new;
end;
$$;
