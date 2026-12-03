-- Kathryn's Bakery – move into its own `bakery` schema
--
-- Moves every public.bakery_* table and function into the `bakery` schema and
-- drops the prefix (public.bakery_products -> bakery.products). Data, indexes,
-- triggers and RLS policies move with their tables.
--
-- Stays where it was: public.site_admins / public.is_site_admin() (shared with
-- the other apps) and the `bakery-images` storage bucket.
--
-- After running: add `bakery` to Project Settings -> Data API -> Exposed schemas.
--
-- Run after 0002_timeline.sql. Safe to re-run.

create schema if not exists bakery;

grant usage on schema bakery to anon, authenticated, service_role;

do $$
declare
  t text;
begin
  foreach t in array array[
    'site_content', 'ingredients', 'recipes', 'recipe_ingredients', 'products',
    'featured_items', 'inventory_items', 'inventory_transactions', 'timeline_events'
  ] loop
    if to_regclass('public.bakery_' || t) is not null and to_regclass('bakery.' || t) is null then
      execute format('alter table public.%I set schema bakery', 'bakery_' || t);
      execute format('alter table bakery.%I rename to %I', 'bakery_' || t, t);
    end if;
  end loop;

  if to_regprocedure('public.bakery_touch_updated_at()') is not null then
    alter function public.bakery_touch_updated_at() set schema bakery;
    alter function bakery.bakery_touch_updated_at() rename to touch_updated_at;
  end if;

  if to_regprocedure('public.bakery_apply_inventory_tx()') is not null then
    alter function public.bakery_apply_inventory_tx() set schema bakery;
    alter function bakery.bakery_apply_inventory_tx() rename to apply_inventory_tx;
  end if;
end $$;

-- Function bodies referenced public.bakery_*; repoint them.
create or replace function bakery.touch_updated_at()
returns trigger language plpgsql set search_path = '' as $$
begin
  new.updated_at = now();
  return new;
end $$;

create or replace function bakery.apply_inventory_tx()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  update bakery.inventory_items set quantity = quantity + new.change where id = new.item_id;
  return new;
end $$;
revoke execute on function bakery.apply_inventory_tx() from public, anon, authenticated;

-- RLS policy that joined public.bakery_recipes follows the rename automatically
-- (policies store OIDs, not names), so no policy changes are needed.

-- Table privileges for the Data API roles (RLS still decides what each can see).
grant select, insert, update, delete on all tables in schema bakery to anon, authenticated, service_role;
alter default privileges in schema bakery
  grant select, insert, update, delete on tables to anon, authenticated, service_role;
