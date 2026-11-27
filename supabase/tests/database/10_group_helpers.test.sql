-- T-69, phase 2: is_dev(), is_group_admin(group_id), is_group_member(group_id) and is_admin().
--
-- Cast (ids end in b1..b5), two groups g1 and g2:
--   b1 Admin          admin of g1 only
--   b2 Member         player in g1
--   b3 Dev            profiles.is_dev, in no group
--   b4 Removed admin  admin row in g1 with active = false
--   b5 Nobody         in no group
begin;
select plan(20);

-- Set-up, as the database owner
select tests.create_user('00000000-0000-0000-0000-0000000001b1', 'admin@test.local',   '{"full_name":"Admin"}');
select tests.create_user('00000000-0000-0000-0000-0000000001b2', 'member@test.local',  '{"full_name":"Member"}');
select tests.create_user('00000000-0000-0000-0000-0000000001b3', 'dev@test.local',     '{"full_name":"Dev"}');
select tests.create_user('00000000-0000-0000-0000-0000000001b4', 'removed@test.local', '{"full_name":"Removed"}');
select tests.create_user('00000000-0000-0000-0000-0000000001b5', 'nobody@test.local',  '{"full_name":"Nobody"}');

update profiles set is_dev = true where id = '00000000-0000-0000-0000-0000000001b3';

insert into groups (id, name) values
  ('00000000-0000-0000-0000-0000000001a1', 'Group one'),
  ('00000000-0000-0000-0000-0000000001a2', 'Group two');

insert into group_members (group_id, player_id, role, active) values
  ('00000000-0000-0000-0000-0000000001a1', '00000000-0000-0000-0000-0000000001b1', 'admin',  true),
  ('00000000-0000-0000-0000-0000000001a1', '00000000-0000-0000-0000-0000000001b2', 'player', true),
  ('00000000-0000-0000-0000-0000000001a1', '00000000-0000-0000-0000-0000000001b4', 'admin',  false);

-- The admin of g1: admin there, nothing in g2
select tests.act_as('00000000-0000-0000-0000-0000000001b1');
select is(is_dev(), false, 'a group admin is not a Dev');
select is(is_group_admin('00000000-0000-0000-0000-0000000001a1'), true,  'an admin is admin of their own group');
select is(is_group_admin('00000000-0000-0000-0000-0000000001a2'), false, 'an admin of g1 is not admin of g2');
select is(is_group_member('00000000-0000-0000-0000-0000000001a1'), true,  'an admin is a member of their own group');
select is(is_group_member('00000000-0000-0000-0000-0000000001a2'), false, 'an admin of g1 is not a member of g2');
select is(is_admin(), true, 'is_admin() is true for an admin of any group');

-- A plain member of g1
reset role;
select tests.act_as('00000000-0000-0000-0000-0000000001b2');
select is(is_group_admin('00000000-0000-0000-0000-0000000001a1'), false, 'a player is not admin');
select is(is_group_member('00000000-0000-0000-0000-0000000001a1'), true, 'a player is a member of their group');
select is(is_admin(), false, 'is_admin() is false for a plain player');

-- The Dev: admin and member everywhere, without belonging to any group
reset role;
select tests.act_as('00000000-0000-0000-0000-0000000001b3');
select is(is_dev(), true, 'a Dev is a Dev');
select is(is_group_admin('00000000-0000-0000-0000-0000000001a2'), true, 'a Dev is admin of every group');
select is(is_group_member('00000000-0000-0000-0000-0000000001a1'), true, 'a Dev is a member of every group');
select is(is_admin(), true, 'is_admin() is true for a Dev');

-- An admin who was removed from the group (active = false) is nothing there
reset role;
select tests.act_as('00000000-0000-0000-0000-0000000001b4');
select is(is_group_admin('00000000-0000-0000-0000-0000000001a1'), false, 'a removed admin is not admin');
select is(is_group_member('00000000-0000-0000-0000-0000000001a1'), false, 'a removed admin is not a member');
select is(is_admin(), false, 'is_admin() is false for a removed admin');

-- Somebody in no group
reset role;
select tests.act_as('00000000-0000-0000-0000-0000000001b5');
select is(is_group_member('00000000-0000-0000-0000-0000000001a1'), false, 'someone in no group is not a member');

-- Signed out
reset role;
select tests.act_as_anon();
select throws_ok($$select is_dev()$$,                                                    '42501', null, 'anon cannot call is_dev()');
select throws_ok($$select is_group_admin('00000000-0000-0000-0000-0000000001a1')$$,  '42501', null, 'anon cannot call is_group_admin()');
select throws_ok($$select is_group_member('00000000-0000-0000-0000-0000000001a1')$$, '42501', null, 'anon cannot call is_group_member()');

select * from finish();
rollback;
