-- T-69, phase 1: the groups and group_members tables, profiles.is_dev and seasons.group_id.
begin;
select plan(10);

-- The tables exist, and row-level security is on
select has_table('public', 'groups',        'groups table exists');
select has_table('public', 'group_members', 'group_members table exists');
select ok(
  coalesce((select relrowsecurity from pg_class where oid = to_regclass('public.groups')), false),
  'RLS is on for groups'
);
select ok(
  coalesce((select relrowsecurity from pg_class where oid = to_regclass('public.group_members')), false),
  'RLS is on for group_members'
);

-- The key and the new columns
select col_is_pk('public', 'group_members', array['group_id', 'player_id'], 'group_members is keyed by group + player');
select has_column('public', 'profiles', 'is_dev', 'profiles has is_dev');
select col_not_null('public', 'profiles', 'is_dev', 'is_dev can''t be null');
select col_not_null('public', 'seasons', 'group_id', 'every season belongs to a group');

-- A signed-out visitor reads nothing
select tests.act_as_anon();
select throws_ok($$select * from groups$$,        '42501', null, 'anon cannot read groups');
select throws_ok($$select * from group_members$$, '42501', null, 'anon cannot read group_members');

select * from finish();
rollback;
