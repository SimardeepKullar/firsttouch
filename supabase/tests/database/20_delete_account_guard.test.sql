-- T-69, phase 4: delete_my_account refuses for a group's only admin while the group
-- still has other active members (they'd be left with nobody to run it).
--
-- Cast (ids end in e1..e6), three groups:
--   g1: e1 only admin, e2 active player
--   g2: e3 only admin, e5 inactive player (no other *active* member)
--   g3: e4 and e6 both admins
begin;
select plan(15);

select tests.create_user('00000000-0000-0000-0000-0000000011e1', 'a1@test.local', '{"full_name":"Admin One"}');
select tests.create_user('00000000-0000-0000-0000-0000000011e2', 'p2@test.local', '{"full_name":"Player Two"}');
select tests.create_user('00000000-0000-0000-0000-0000000011e3', 'a3@test.local', '{"full_name":"Admin Three"}');
select tests.create_user('00000000-0000-0000-0000-0000000011e4', 'a4@test.local', '{"full_name":"Admin Four"}');
select tests.create_user('00000000-0000-0000-0000-0000000011e5', 'p5@test.local', '{"full_name":"Player Five"}');
select tests.create_user('00000000-0000-0000-0000-0000000011e6', 'a6@test.local', '{"full_name":"Admin Six"}');

insert into groups (id, name) values
  ('00000000-0000-0000-0000-0000000011a1', 'Group one'),
  ('00000000-0000-0000-0000-0000000011a2', 'Group two'),
  ('00000000-0000-0000-0000-0000000011a3', 'Group three');

insert into group_members (group_id, player_id, role, active) values
  ('00000000-0000-0000-0000-0000000011a1', '00000000-0000-0000-0000-0000000011e1', 'admin',  true),
  ('00000000-0000-0000-0000-0000000011a1', '00000000-0000-0000-0000-0000000011e2', 'player', true),
  ('00000000-0000-0000-0000-0000000011a2', '00000000-0000-0000-0000-0000000011e3', 'admin',  true),
  ('00000000-0000-0000-0000-0000000011a2', '00000000-0000-0000-0000-0000000011e5', 'player', false),
  ('00000000-0000-0000-0000-0000000011a3', '00000000-0000-0000-0000-0000000011e4', 'admin',  true),
  ('00000000-0000-0000-0000-0000000011a3', '00000000-0000-0000-0000-0000000011e6', 'admin',  true);

-- my_sole_admin_group() tells the app ahead of time, so Settings can say so before Delete
select has_function('public', 'my_sole_admin_group', array[]::text[], 'my_sole_admin_group exists');
select tests.act_as_anon();
select throws_ok('select my_sole_admin_group()', '42501', null, 'anon cannot call my_sole_admin_group');
reset role;
select tests.act_as('00000000-0000-0000-0000-0000000011e1');
select is(my_sole_admin_group(), 'Group one', 'the only admin of a group with other active members gets that group''s name');
reset role;
select tests.act_as('00000000-0000-0000-0000-0000000011e3');
select is(my_sole_admin_group(), null, 'the only admin of a group with no other active members gets null');
reset role;
select tests.act_as('00000000-0000-0000-0000-0000000011e4');
select is(my_sole_admin_group(), null, 'one of two admins gets null');
reset role;
select tests.act_as('00000000-0000-0000-0000-0000000011e2');
select is(my_sole_admin_group(), null, 'a player gets null');
reset role;
select set_config('request.jwt.claims', '', true);
select is(my_sole_admin_group(), null, 'with no signed-in user it is null');

-- The only admin of a group with other active members: refused, account kept
select tests.act_as('00000000-0000-0000-0000-0000000011e1');
select throws_ok(
  'select delete_my_account()',
  'P0001', 'Transfer admin first: you''re the only admin of Group one.',
  'the only admin of a group with other active members cannot delete their account'
);
reset role;
select is((select count(*)::int from auth.users where id = '00000000-0000-0000-0000-0000000011e1'), 1, 'the refused account still exists');

-- The only admin, but nobody else active in the group: allowed
select tests.act_as('00000000-0000-0000-0000-0000000011e3');
select lives_ok('select delete_my_account()', 'the only admin of a group with no other active members can delete their account');
reset role;
select is((select count(*)::int from auth.users where id = '00000000-0000-0000-0000-0000000011e3'), 0, 'that account is gone');

-- One of two admins: allowed
select tests.act_as('00000000-0000-0000-0000-0000000011e4');
select lives_ok('select delete_my_account()', 'one of two admins can delete their account');
reset role;
select is((select count(*)::int from auth.users where id = '00000000-0000-0000-0000-0000000011e4'), 0, 'that account is gone');

-- A plain player: allowed
select tests.act_as('00000000-0000-0000-0000-0000000011e2');
select lives_ok('select delete_my_account()', 'a player can delete their account');
reset role;
select is((select count(*)::int from auth.users where id = '00000000-0000-0000-0000-0000000011e2'), 0, 'that account is gone');

select * from finish();
rollback;
