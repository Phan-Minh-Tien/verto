-- Kho TMĐT: tạo bảng dữ liệu trên Supabase.
-- Cách dùng: Supabase → SQL Editor → New query → dán toàn bộ file này → Run.
-- Chạy lại nhiều lần cũng không sao.

create table if not exists public.docs (
  col        text        not null,
  id         text        not null,
  data       jsonb       not null default '{}'::jsonb,
  updated_at timestamptz not null default now(),
  updated_by uuid        default auth.uid(),
  primary key (col, id)
);
alter table public.docs replica identity full;
alter table public.docs enable row level security;

-- Chỉ người đã đăng nhập mới đọc/ghi được (người lạ có link cũng không xem được dữ liệu)
drop policy if exists "docs_select" on public.docs;
drop policy if exists "docs_insert" on public.docs;
drop policy if exists "docs_update" on public.docs;
drop policy if exists "docs_delete" on public.docs;
create policy "docs_select" on public.docs for select to authenticated using (true);
create policy "docs_insert" on public.docs for insert to authenticated with check (true);
create policy "docs_update" on public.docs for update to authenticated using (true) with check (true);
create policy "docs_delete" on public.docs for delete to authenticated using (true);

-- Gộp sâu 2 đối tượng JSON (dùng khi nhiều người cùng ghi một ngày)
create or replace function public.jsonb_deep_merge(a jsonb, b jsonb)
returns jsonb language plpgsql immutable as $$
declare k text; v jsonb; r jsonb;
begin
  if a is null or b is null or jsonb_typeof(a) <> 'object' or jsonb_typeof(b) <> 'object' then
    return b;
  end if;
  r := a;
  for k, v in select * from jsonb_each(b) loop
    r := jsonb_set(r, array[k], public.jsonb_deep_merge(r -> k, v), true);
  end loop;
  return r;
end $$;

create or replace function public.merge_doc(p_col text, p_id text, p_patch jsonb)
returns void language sql security invoker as $$
  insert into public.docs (col, id, data) values (p_col, p_id, p_patch)
  on conflict (col, id) do update
    set data = public.jsonb_deep_merge(public.docs.data, excluded.data),
        updated_at = now(), updated_by = auth.uid();
$$;
revoke execute on function public.merge_doc(text, text, jsonb) from anon;

-- Bật cập nhật tức thì (người này nhập, người kia thấy ngay)
do $$ begin
  alter publication supabase_realtime add table public.docs;
exception when duplicate_object then null; when undefined_object then null;
end $$;
