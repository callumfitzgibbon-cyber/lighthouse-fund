-- Lighthouse Fund database update, 3 December 2026: the macro desk.
-- Paste this whole file into the Supabase SQL editor and run it once.
-- It adds macro positions (index futures, bond futures, the Australian dollar and gold),
-- which analysts propose and the fund manager opens and closes. When a position is closed,
-- its profit or loss goes on the permanent record as a "macro" entry and changes the fund's cash.
-- It is safe to run more than once. It does NOT change any existing trades.

-- ---------- 1. the trade record accepts macro results ----------
alter table public.trades drop constraint if exists trades_type_check;
alter table public.trades add constraint trades_type_check
  check (type in ('buy', 'sell', 'dividend', 'deposit', 'macro'));
alter table public.trades drop constraint if exists trade_shape;
alter table public.trades add constraint trade_shape check (
  (type in ('buy', 'sell') and code is not null and quantity is not null and price is not null and sleeve is not null)
  or (type in ('dividend', 'deposit', 'macro') and cash_amount is not null)
);

-- ---------- 2. macro positions ----------
create table if not exists public.macro_positions (
  id bigserial primary key,
  created_at timestamptz not null default now(),
  created_by uuid default auth.uid(),
  proposer_name text,
  instrument text not null check (instrument in ('SPI', 'BONDS', 'AUDUSD', 'GOLD')),
  direction text not null check (direction in ('long', 'short')),
  notional numeric not null check (notional > 0),
  stop_pct numeric not null check (stop_pct > 0 and stop_pct <= 0.5),
  view text not null,
  review_date date,
  status text not null default 'pending' check (status in ('pending', 'open', 'closed', 'rejected')),
  decided_name text,
  decided_at timestamptz,
  entry_price numeric,
  opened_at timestamptz,
  exit_price numeric,
  closed_at timestamptz,
  closed_name text,
  close_reason text,
  realized_pnl numeric
);
alter table public.macro_positions enable row level security;
drop policy if exists "macro positions are visible to members" on public.macro_positions;
create policy "macro positions are visible to members" on public.macro_positions
  for select to authenticated using (true);
revoke all on public.macro_positions from anon, authenticated;
grant select on public.macro_positions to authenticated;

-- ---------- 3. what members can do (all through these functions) ----------
-- An analyst or the fund manager proposes a position.
create or replace function public.macro_propose(p_instrument text, p_direction text, p_notional numeric,
  p_stop_pct numeric, p_view text, p_review_date date, p_name text)
returns bigint
language plpgsql
security definer
set search_path = public
as $$
declare
  v_id bigint;
begin
  if coalesce(public.current_role_name(), 'viewer') not in ('admin', 'trader') then
    raise exception 'Only analysts and the fund manager can propose macro positions';
  end if;
  if upper(p_instrument) = 'GOLD' and p_direction <> 'long' then
    raise exception 'Gold can only be held long';
  end if;
  if coalesce(btrim(p_view), '') = '' then
    raise exception 'Write the view behind the position';
  end if;
  insert into public.macro_positions (created_by, proposer_name, instrument, direction, notional, stop_pct, view, review_date)
  values (auth.uid(), left(p_name, 80), upper(p_instrument), p_direction, round(p_notional, 2), p_stop_pct, left(p_view, 2000), p_review_date)
  returning id into v_id;
  return v_id;
end;
$$;

-- The fund manager opens a proposed position at the current price.
create or replace function public.macro_approve(p_id bigint, p_price numeric, p_name text)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if coalesce(public.current_role_name(), 'viewer') <> 'admin' then
    raise exception 'Only the fund manager can open a macro position';
  end if;
  if p_price is null or p_price <= 0 then
    raise exception 'No price for that instrument right now';
  end if;
  update public.macro_positions
     set status = 'open', entry_price = p_price, opened_at = now(), decided_at = now(), decided_name = left(p_name, 80)
   where id = p_id and status = 'pending';
  if not found then
    raise exception 'That proposal is no longer waiting';
  end if;
end;
$$;

-- The fund manager turns a proposal down, or the person who proposed it withdraws it.
create or replace function public.macro_reject(p_id bigint, p_name text)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  update public.macro_positions
     set status = 'rejected', decided_at = now(), decided_name = left(p_name, 80)
   where id = p_id and status = 'pending'
     and (coalesce(public.current_role_name(), 'viewer') = 'admin' or created_by = auth.uid());
  if not found then
    raise exception 'That proposal is no longer waiting, or it is not yours to withdraw';
  end if;
end;
$$;

-- The fund manager closes an open position at the current price. The profit or loss goes on the record.
create or replace function public.macro_close(p_id bigint, p_price numeric, p_reason text, p_name text)
returns numeric
language plpgsql
security definer
set search_path = public
as $$
declare
  v public.macro_positions;
  v_pnl numeric;
begin
  if coalesce(public.current_role_name(), 'viewer') <> 'admin' then
    raise exception 'Only the fund manager can close a macro position';
  end if;
  if p_price is null or p_price <= 0 then
    raise exception 'No price for that instrument right now';
  end if;
  select * into v from public.macro_positions where id = p_id and status = 'open' for update;
  if not found then
    raise exception 'That position is not open';
  end if;
  v_pnl := round((case when v.direction = 'long' then 1 else -1 end) * v.notional * (p_price / v.entry_price - 1), 2);
  update public.macro_positions
     set status = 'closed', exit_price = p_price, closed_at = now(), closed_name = left(p_name, 80),
         close_reason = left(p_reason, 200), realized_pnl = v_pnl
   where id = p_id;
  perform set_config('lighthouse.macro_close', '1', true);
  insert into public.trades (type, code, cash_amount, note, trader_name)
  values ('macro', v.instrument, v_pnl,
          initcap(v.direction) || ' ' || v.instrument || ', ' || to_char(v.notional, 'FM999,999,990') || ' notional, '
            || v.entry_price || ' to ' || p_price || coalesce(' (' || nullif(btrim(p_reason), '') || ')', ''),
          left(p_name, 80));
  perform set_config('lighthouse.macro_close', '', true);
  return v_pnl;
end;
$$;

revoke all on function public.macro_propose(text, text, numeric, numeric, text, date, text) from public, anon;
revoke all on function public.macro_approve(bigint, numeric, text) from public, anon;
revoke all on function public.macro_reject(bigint, text) from public, anon;
revoke all on function public.macro_close(bigint, numeric, text, text) from public, anon;
grant execute on function public.macro_propose(text, text, numeric, numeric, text, date, text) to authenticated;
grant execute on function public.macro_approve(bigint, numeric, text) to authenticated;
grant execute on function public.macro_reject(bigint, text) to authenticated;
grant execute on function public.macro_close(bigint, numeric, text, text) to authenticated;

-- ---------- 4. the trade check counts macro results as cash ----------
create or replace function public.check_trade()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_cash numeric;
  v_held numeric;
  v_value numeric;
  v_window bigint := floor(extract(epoch from now()) / 300);
  v_from_order boolean := coalesce(current_setting('lighthouse.order_fill', true), '') = '1';
  v_from_macro boolean := coalesce(current_setting('lighthouse.macro_close', true), '') = '1';
begin
  -- One trade at a time, so two orders cannot both spend the same cash.
  perform pg_advisory_xact_lock(727001);

  if v_from_order then
    -- A limit order being filled: it was approved when it was placed.
    new.created_at := now();
  elsif auth.uid() is not null then
    new.created_by := auth.uid();
    new.created_at := now();
  end if;
  new.code := upper(new.code);

  if new.type in ('buy', 'sell') then
    -- Every trade goes through the fund manager: anyone else needs the current code
    -- (or the one that expired in the last five minutes).
    if not v_from_order and auth.uid() is not null and coalesce(public.current_role_name(), 'viewer') <> 'admin' then
      if new.approval_code is null
         or btrim(new.approval_code) not in (public.trade_code_for(v_window), public.trade_code_for(v_window - 1)) then
        raise exception 'That approval code is wrong or has expired. Ask the fund manager for the current code.';
      end if;
    end if;
    new.approved := true;
    new.approval_code := null;

    v_value := new.quantity * new.price;
    new.brokerage := 0;
    new.cash_amount := null;

    select coalesce(sum(case
        when type in ('deposit', 'dividend', 'macro') then cash_amount
        when type = 'buy' then -(quantity * price + brokerage)
        when type = 'sell' then quantity * price - brokerage
      end), 0)
    into v_cash from public.trades;

    select coalesce(sum(case when type = 'buy' then quantity when type = 'sell' then -quantity else 0 end), 0)
    into v_held from public.trades where code = new.code;

    if new.type = 'buy' and v_value > v_cash then
      raise exception 'Not enough cash for this order';
    end if;
    if new.type = 'sell' and new.quantity > v_held then
      raise exception 'The fund does not hold that many shares';
    end if;
  elsif new.type = 'macro' then
    -- Only written by macro_close, when a position is closed.
    if not v_from_macro then
      raise exception 'Macro results are recorded by closing a position on the Macro page';
    end if;
    new.brokerage := 0;
    new.approval_code := null;
    new.quantity := null;
    new.price := null;
    new.sleeve := null;
  else
    new.brokerage := 0;
    new.approval_code := null;
    if auth.uid() is not null and coalesce(public.current_role_name(), 'viewer') <> 'admin' then
      raise exception 'Only a fund manager can add capital or record dividends';
    end if;
    if new.type = 'dividend' then
      new.code := upper(new.code);
      new.quantity := null;
      new.price := null;
      new.sleeve := null;
      if new.code is null or new.cash_amount is null or new.cash_amount <= 0 then
        raise exception 'A dividend needs a stock and an amount above zero';
      end if;
    end if;
  end if;
  return new;
end;
$$;

-- ---------- 5. the daily value counts macro results as cash ----------
-- Only runs if update-2026-11-13e.sql (the performance chart) has been run.
do $outer$
begin
  if to_regclass('public.fund_snapshots') is null then
    return;
  end if;
  execute $f$
create or replace function public.record_snapshot(p_csv text)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_today date := (now() at time zone 'Australia/Sydney')::date;
  v_cash numeric;
  v_holdings numeric;
  v_missing int;
  v_bench numeric;
  v_bench_date text;
begin
  create temp table if not exists lh_feed (code text primary key, price numeric, trade_date text) on commit drop;
  truncate lh_feed;
  insert into lh_feed
  select upper(f[1]), case when f[2] ~ '^[0-9.]+$' then f[2]::numeric else 0 end, f[5]
  from (
    select string_to_array(replace(l, '"', ''), ',') as f
    from regexp_split_to_table(p_csv, E'\r?\n') as l
    where l ~ '^"?[A-Za-z0-9]+"?,'
  ) x
  where array_length(f, 1) >= 5 and upper(f[1]) <> 'CODE'
  on conflict (code) do nothing;

  select price, trade_date into v_bench, v_bench_date from lh_feed where code = 'VAS';
  if v_bench is null or v_bench <= 0 or v_bench_date is distinct from to_char(v_today, 'YYYY-MM-DD') then
    return false;
  end if;

  select coalesce(sum(case
      when type in ('deposit', 'dividend', 'macro') then cash_amount
      when type = 'buy' then -(quantity * price + brokerage)
      when type = 'sell' then quantity * price - brokerage
    end), 0)
  into v_cash from public.trades;

  select coalesce(sum(h.qty * coalesce(f.price, 0)), 0),
         count(*) filter (where coalesce(f.price, 0) <= 0)
  into v_holdings, v_missing
  from (
    select code, sum(case when type = 'buy' then quantity when type = 'sell' then -quantity else 0 end) as qty
    from public.trades where type in ('buy', 'sell') group by code
  ) h
  left join lh_feed f on f.code = h.code
  where h.qty > 0;

  if v_missing > 0 then
    return false;
  end if;

  insert into public.fund_snapshots (day, fund_value, cash, benchmark_price, updated_at)
  values (v_today, round(v_cash + v_holdings, 2), round(v_cash, 2), v_bench, now())
  on conflict (day) do update
    set fund_value = excluded.fund_value, cash = excluded.cash,
        benchmark_price = excluded.benchmark_price, updated_at = now();
  return true;
end;
$$;
$f$;
  execute 'revoke all on function public.record_snapshot(text) from public, anon, authenticated';
end;
$outer$;

-- Show that it worked: the new table, empty for now.
select 'macro desk ready' as status, count(*) as macro_positions from public.macro_positions;

notify pgrst, 'reload schema';
