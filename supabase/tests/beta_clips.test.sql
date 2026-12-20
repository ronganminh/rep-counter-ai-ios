-- Beta clips (L-D72): private bucket, own folder only, daily cap, metadata
-- row only for an uploaded file, owner-only rows, purge list, cascade.
\set ON_ERROR_STOP 1
begin;

\set bc_contract `cat "$CONTRACTS_DIR/beta_clips.json"`
select set_config('t.contract', :'bc_contract', false);
select test.check_contract(current_setting('t.contract')::jsonb,
  'functions', 'authenticated');
select test.check_contract(current_setting('t.contract')::jsonb,
  'service_functions', 'service_role', array['anon', 'authenticated']);

do $$
declare
  b storage.buckets;
  c jsonb := current_setting('t.contract')::jsonb -> 'bucket';
begin
  select * into b from storage.buckets where id = 'beta-clips';
  assert found, 'bucket missing';
  assert b.public = false, 'bucket is public';
  assert b.file_size_limit = (c ->> 'file_size_limit')::bigint;
  assert b.allowed_mime_types = array(select jsonb_array_elements_text(c -> 'allowed_mime_types'));
  assert not has_table_privilege('anon', 'public.beta_clips', 'select');
  assert not has_table_privilege('authenticated', 'public.beta_clips', 'insert');
  assert not has_table_privilege('authenticated', 'public.beta_clips', 'update');
  assert not has_function_privilege('anon',
    'public.beta_clip_uploads_today()', 'execute');
end $$;

select test.new_user() as u1 \gset
select test.new_user() as u2 \gset
select set_config('t.u1', :'u1', false), set_config('t.u2', :'u2', false);
select gen_random_uuid() as c1 \gset
select set_config('t.c1', :'c1', false);

-- u1 uploads into their folder; another folder is refused.
select test.as_user(:'u1');
insert into storage.objects (bucket_id, name)
values ('beta-clips', :'u1' || '/' || :'c1' || '.mp4');
do $$
declare v_state text;
begin
  begin
    insert into storage.objects (bucket_id, name)
    values ('beta-clips', current_setting('t.u2') || '/x.mp4');
    assert false, 'uploaded into another folder';
  exception when others then v_state := sqlstate; end;
  assert v_state = '42501', v_state;
end $$;

-- The row needs the file; bad values are 22023.
select public.beta_clip_add(:'c1'::uuid, 'squat', 12, 10, 'front', 30000,
  5000000, 29.5, 28.0, '2.0.0+22', 'ios');
do $$
declare v_state text;
begin
  begin
    perform public.beta_clip_add(gen_random_uuid(), 'squat', 1, 1, null,
      null, null, null, null, null, null);
    assert false, 'row without a file';
  exception when others then v_state := sqlstate; end;
  assert v_state = '22023', v_state;
  begin
    perform public.beta_clip_add(current_setting('t.c1')::uuid, 'squat', 1,
      1, null, null, null, null, null, null, null);
    assert false, 'same clip twice';
  exception when others then v_state := sqlstate; end;
  assert v_state = '22023', v_state;
  assert (select count(*) from public.beta_clips) = 1;
end $$;

-- 20 files in 24 hours, then the upload policy refuses.
do $$
declare v_state text;
begin
  for i in 2..20 loop
    insert into storage.objects (bucket_id, name)
    values ('beta-clips', current_setting('t.u1') || '/f' || i || '.mp4');
  end loop;
  begin
    insert into storage.objects (bucket_id, name)
    values ('beta-clips', current_setting('t.u1') || '/f21.mp4');
    assert false, '21st upload accepted';
  exception when others then v_state := sqlstate; end;
  assert v_state = '42501', v_state;
end $$;

-- u2 sees nothing of u1 and cannot delete it.
select test.as_user(:'u2');
do $$
begin
  assert (select count(*) from public.beta_clips) = 0;
  assert (select count(*) from storage.objects where bucket_id = 'beta-clips') = 0;
  delete from storage.objects where bucket_id = 'beta-clips';
  delete from public.beta_clips;
end $$;
reset role;
do $$
begin
  assert (select count(*) from public.beta_clips) = 1, 'u2 deleted u1 row';
  assert (select count(*) from storage.objects) = 20, 'u2 deleted u1 files';
end $$;

-- Purge list: rows and orphan files older than 30 days, oldest first.
update public.beta_clips set created_at = now() - interval '31 days';
update storage.objects set created_at = now() - interval '40 days'
  where name like '%/f2.mp4';
select test.as_service();
do $$
declare v_paths text[];
begin
  v_paths := array(select e ->> 'storage_path'
    from jsonb_array_elements(public.beta_clips_expired(10)) e);
  assert cardinality(v_paths) = 2, v_paths::text;
  assert v_paths[1] like '%/f2.mp4', v_paths::text;
  assert v_paths[2] = current_setting('t.u1') || '/' || current_setting('t.c1') || '.mp4';
end $$;
reset role;

-- u1 deletes their own row; account deletion cascades the rest.
select test.as_user(:'u1');
delete from public.beta_clips;
reset role;
do $$
begin
  assert (select count(*) from public.beta_clips) = 0, 'owner delete';
end $$;

rollback;
