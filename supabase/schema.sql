-- Crave & Sip database foundation
-- Run this entire file in Supabase SQL Editor.
create extension if not exists pgcrypto;

create table if not exists public.admin_users (
  user_id uuid primary key references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);

create table if not exists public.menu_items (
  id text primary key,
  name text not null,
  category text not null,
  price numeric(10,2) not null check (price >= 0),
  available boolean not null default true,
  description text,
  image_url text,
  updated_at timestamptz not null default now()
);

create table if not exists public.cafe_tables (
  table_number text primary key,
  active boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.orders (
  id uuid primary key default gen_random_uuid(),
  tracking_code text not null unique default upper(substr(encode(gen_random_bytes(6),'hex'),1,10)),
  customer_name text not null,
  customer_phone text not null,
  table_number text not null,
  notes text,
  subtotal numeric(10,2) not null check (subtotal >= 0),
  status text not null default 'received'
    check (status in ('received','accepted','preparing','ready','served','cancelled')),
  payment_method text not null default 'pay_at_cafe'
    check (payment_method in ('pay_at_cafe','online')),
  payment_status text not null default 'pending'
    check (payment_status in ('pending','paid','failed','refunded')),
  consent_whatsapp boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.order_items (
  id bigint generated always as identity primary key,
  order_id uuid not null references public.orders(id) on delete cascade,
  menu_item_id text,
  item_name text not null,
  quantity integer not null check (quantity > 0),
  unit_price numeric(10,2) not null check (unit_price >= 0),
  customizations jsonb not null default '{}'::jsonb
);

create table if not exists public.reviews (
  id uuid primary key default gen_random_uuid(),
  customer_name text not null,
  rating integer not null check (rating between 1 and 5),
  comment text,
  approved boolean not null default false,
  created_at timestamptz not null default now()
);

create table if not exists public.loyalty_accounts (
  phone text primary key,
  customer_name text not null,
  points integer not null default 0 check (points >= 0),
  updated_at timestamptz not null default now()
);

create table if not exists public.offers (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  description text,
  discount_type text not null default 'fixed' check (discount_type in ('fixed','percent')),
  discount_value numeric(10,2) not null default 0 check (discount_value >= 0),
  active boolean not null default true,
  starts_at timestamptz,
  ends_at timestamptz,
  created_at timestamptz not null default now()
);

-- Public menu and active offers can be read by customers.
alter table public.menu_items enable row level security;
alter table public.cafe_tables enable row level security;
alter table public.orders enable row level security;
alter table public.order_items enable row level security;
alter table public.reviews enable row level security;
alter table public.loyalty_accounts enable row level security;
alter table public.offers enable row level security;
alter table public.admin_users enable row level security;

drop policy if exists "Public can read menu" on public.menu_items;
create policy "Public can read menu" on public.menu_items for select to anon, authenticated using (true);
drop policy if exists "Admins manage menu" on public.menu_items;
create policy "Admins manage menu" on public.menu_items for all to authenticated
using (exists(select 1 from public.admin_users a where a.user_id = auth.uid()))
with check (exists(select 1 from public.admin_users a where a.user_id = auth.uid()));

drop policy if exists "Public can read active tables" on public.cafe_tables;
create policy "Public can read active tables" on public.cafe_tables for select to anon, authenticated using (active = true);
drop policy if exists "Admins manage tables" on public.cafe_tables;
create policy "Admins manage tables" on public.cafe_tables for all to authenticated
using (exists(select 1 from public.admin_users a where a.user_id = auth.uid()))
with check (exists(select 1 from public.admin_users a where a.user_id = auth.uid()));

drop policy if exists "Admins read orders" on public.orders;
create policy "Admins read orders" on public.orders for select to authenticated
using (exists(select 1 from public.admin_users a where a.user_id = auth.uid()));
drop policy if exists "Admins update orders" on public.orders;
create policy "Admins update orders" on public.orders for update to authenticated
using (exists(select 1 from public.admin_users a where a.user_id = auth.uid()))
with check (exists(select 1 from public.admin_users a where a.user_id = auth.uid()));

drop policy if exists "Admins read order items" on public.order_items;
create policy "Admins read order items" on public.order_items for select to authenticated
using (exists(select 1 from public.admin_users a where a.user_id = auth.uid()));

drop policy if exists "Public submit reviews" on public.reviews;
create policy "Public submit reviews" on public.reviews for insert to anon, authenticated with check (approved = false);
drop policy if exists "Public read approved reviews" on public.reviews;
create policy "Public read approved reviews" on public.reviews for select to anon, authenticated using (approved = true);
drop policy if exists "Admins manage reviews" on public.reviews;
create policy "Admins manage reviews" on public.reviews for all to authenticated
using (exists(select 1 from public.admin_users a where a.user_id = auth.uid()))
with check (exists(select 1 from public.admin_users a where a.user_id = auth.uid()));

drop policy if exists "Public read active offers" on public.offers;
create policy "Public read active offers" on public.offers for select to anon, authenticated using (active = true);
drop policy if exists "Admins manage offers" on public.offers;
create policy "Admins manage offers" on public.offers for all to authenticated
using (exists(select 1 from public.admin_users a where a.user_id = auth.uid()))
with check (exists(select 1 from public.admin_users a where a.user_id = auth.uid()));

-- Customers create orders through this function; raw table inserts stay blocked.
create or replace function public.create_cafe_order(
  p_customer_name text,
  p_customer_phone text,
  p_table_number text,
  p_notes text,
  p_items jsonb,
  p_consent_whatsapp boolean default false,
  p_payment_method text default 'pay_at_cafe'
)
returns table(order_id uuid, tracking_code text, subtotal numeric)
language plpgsql
security definer
set search_path = public
as $$
declare
  v_order_id uuid;
  v_tracking text;
  v_subtotal numeric(10,2) := 0;
  v_item jsonb;
  v_menu menu_items%rowtype;
  v_qty integer;
begin
  if coalesce(trim(p_customer_name),'') = '' or coalesce(trim(p_customer_phone),'') = '' or coalesce(trim(p_table_number),'') = '' then
    raise exception 'Name, phone and table number are required';
  end if;
  if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    raise exception 'At least one order item is required';
  end if;
  if p_payment_method not in ('pay_at_cafe','online') then
    raise exception 'Invalid payment method';
  end if;

  for v_item in select value from jsonb_array_elements(p_items)
  loop
    v_qty := (v_item->>'quantity')::integer;
    select * into v_menu from public.menu_items where id = v_item->>'id' and available = true;
    if not found or v_qty < 1 or v_qty > 50 then
      raise exception 'Invalid or unavailable menu item';
    end if;
    v_subtotal := v_subtotal + v_menu.price * v_qty;
  end loop;

  insert into public.orders(customer_name,customer_phone,table_number,notes,subtotal,consent_whatsapp,payment_method)
  values(trim(p_customer_name),trim(p_customer_phone),trim(p_table_number),nullif(trim(coalesce(p_notes,'')),''),v_subtotal,coalesce(p_consent_whatsapp,false),p_payment_method)
  returning id, orders.tracking_code into v_order_id, v_tracking;

  for v_item in select value from jsonb_array_elements(p_items)
  loop
    v_qty := (v_item->>'quantity')::integer;
    select * into v_menu from public.menu_items where id = v_item->>'id' and available = true;
    insert into public.order_items(order_id,menu_item_id,item_name,quantity,unit_price,customizations)
    values(v_order_id,v_menu.id,v_menu.name,v_qty,v_menu.price,coalesce(v_item->'customizations','{}'::jsonb));
  end loop;

  return query select v_order_id,v_tracking,v_subtotal;
end;
$$;

grant execute on function public.create_cafe_order(text,text,text,text,jsonb,boolean,text) to anon, authenticated;

-- Customers can check progress with their unguessable tracking code only.
create or replace function public.track_cafe_order(p_tracking_code text)
returns table(tracking_code text,status text,created_at timestamptz,table_number text)
language sql
security definer
set search_path = public
as $$
  select o.tracking_code,o.status,o.created_at,o.table_number
  from public.orders o
  where o.tracking_code = upper(trim(p_tracking_code))
  limit 1;
$$;
grant execute on function public.track_cafe_order(text) to anon, authenticated;

-- Seed current menu. IDs must match the website's slug format.
insert into public.menu_items(id,name,category,price) values
('virgin-mint-mojito','Virgin Mint Mojito','Mocktails',110),
('blue-lagoon','Blue Lagoon','Mocktails',120),
('watermelon-cooler','Watermelon Cooler','Mocktails',130),
('green-apple-fizz','Green Apple Fizz','Mocktails',140),
('classic-cold-coffee','Classic Cold Coffee','Shakes',120),
('oreo-crunch-shake','Oreo Crunch Shake','Shakes',150),
('dark-chocolate-thick-shake','Dark Chocolate Thick Shake','Shakes',170),
('kitkat-berry-shake','KitKat Berry Shake','Shakes',180),
('fresh-lime-soda','Fresh Lime Soda','Regular Drinks',70),
('lemon-iced-tea','Lemon Iced Tea','Regular Drinks',90),
('peach-iced-tea','Peach Iced Tea','Regular Drinks',100),
('soft-drink-can','Soft Drink (Can)','Regular Drinks',60),
('classic-margherita-8-inch','Classic Margherita (8 inch)','Pizza',160),
('sweet-corn-cheese-pizza','Sweet Corn & Cheese Pizza','Pizza',190),
('farmhouse-veggie-pizza','Farmhouse Veggie Pizza','Pizza',230),
('paneer-tikka-pizza','Paneer Tikka Pizza','Pizza',270),
('crispy-aloo-tikki-burger','Crispy Aloo Tikki Burger','Burgers',60),
('veggie-delight-burger','Veggie Delight Burger','Burgers',75),
('cheese-melt-veg-burger','Cheese Melt Veg Burger','Burgers',85),
('spicy-tandoori-burger','Spicy Tandoori Burger','Burgers',95),
('red-sauce-arrabbiata-pasta','Red Sauce Arrabbiata Pasta','Pasta',150),
('white-sauce-alfredo-pasta','White Sauce Alfredo Pasta','Pasta',170),
('pink-sauce-mix-pasta','Pink Sauce Mix Pasta','Pasta',180),
('salted-french-fries','Salted French Fries','Sides',80),
('peri-peri-masala-fries','Peri-Peri Masala Fries','Sides',100),
('veg-cheese-nuggets-6-pcs','Veg Cheese Nuggets (6 pcs)','Sides',120),
('cheesy-peri-peri-fries','Cheesy Peri-Peri Fries','Sides',140),
('classic-salsa-nachos','Classic Salsa Nachos','Nachos',110),
('loaded-cheese-nachos','Loaded Cheese Nachos','Nachos',150),
('classic-garlic-bread-4-pcs','Classic Garlic Bread (4 pcs)','Garlic Bread',90),
('cheese-garlic-bread-4-pcs','Cheese Garlic Bread (4 pcs)','Garlic Bread',110),
('corn-jalapeno-garlic-bread','Corn & Jalapeno Garlic Bread','Garlic Bread',125),
('veg-coleslaw-grill-sandwich','Veg Coleslaw Grill Sandwich','Sandwiches',90),
('corn-cheese-grill-sandwich','Corn & Cheese Grill Sandwich','Sandwiches',110),
('tandoori-paneer-grill-sandwich','Tandoori Paneer Grill Sandwich','Sandwiches',140)
on conflict (id) do update set name=excluded.name,category=excluded.category,price=excluded.price;

insert into public.cafe_tables(table_number)
values ('01'),('02'),('03'),('04'),('05'),('06'),('07'),('08'),('09'),('10')
on conflict (table_number) do nothing;
