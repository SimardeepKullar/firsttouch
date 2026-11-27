-- T-69, phase 4: make_admin, remove_admin and transfer_admin.
-- A group's admins (and a Dev) make and remove admins there; only an admin of the
-- group (a Dev with no row of their own can't) hands their admin role over.
--
-- Cast (ids end in d1..d6), two groups g1 and g2:
--   d1 admin of g1   d2, d5 players in g1   d3 admin of g2   d4 Dev
--   d6 in no group
begin;
select plan(26);

select tests.create_user('00000000-0000-0000-0000-0000000010d1', 'a1@test.local',  '{"full_name":"Admin One"}');
select tests.create_user('00000000-0000-0000-0000-0000000010d2', 'p2@test.local',  '{"full_name":"Player Two"}');
select tests.create_user('00000000-0000-0000-0000-0000000010d3', 'a3@test.local',  '{"full_name":"Admin Three"}');
select tests.create_user('00000000-0000-0000-0000-0000000010d4', 'dev@test.local', '{"full_name":"Dev"}');
select tests.create_user('00000000-0000-0000-0000-0000000010d5', 'p5@test.local',  '{"full_name":"Player Five"}');
select tests.create_user('00000000-0000-0000-0000-0000000010d6', 'p6@test.local',  '{"full_name":"Player Six"}');

update profiles set is_dev = true where id = '00000000-0000-0000-0000-0000000010d4';

insert into groups (id, name) values
  ('00000000-0000-0000-0000-0000000010a1', 'Group one'),
  ('00000000-0000-0000-0000-0000000010a2', 'Group two');

insert into group_members (group_id, player_id, role) values
  ('00000000-0000-0000-0000-0000000010a1', '00000000-0000-0000-0000-0000000010d1', 'admin'),
  ('00000000-0000-0000-0000-0000000010a1', '00000000-0000-0000-0000-0000000010d2', 'player'),
  ('00000000-0000-0000-0000-0000000010a1', '00000000-0000-0000-0000-0000000010d5', 'player'),
  ('00000000-0000-0000-0000-0000000010a2', '00000000-0000-0000-0000-0000000010d3', 'admin');

select has_function('public', 'make_admin',     array['uuid', 'uuid'], 'make_admin exists');
select has_function('public', 'remove_admin',   array['uuid', 'uuid'], 'remove_admin exists');
select has_function('public', 'transfer_admin', array['uuid', 'uuid'], 'transfer_admin exists');

-- Signed out: can't call them at all
select tests.act_as_anon();
select throws_ok($$select make_admin('00000000-0000-0000-0000-0000000010a1', '00000000-0000-0000-0000-0000000010d2')$$, '42501', null, 'anon cannot call make_admin');
select throws_ok($$select remove_admin('00000000-0000-0000-0000-0000000010a1', '00000000-0000-0000-0000-0000000010d1')$$, '42501', null, 'anon cannot call remove_admin');
select throws_ok($$select transfer_admin('00000000-0000-0000-0000-0000000010a1', '00000000-0000-0000-0000-0000000010d2')$$, '42501', null, 'anon cannot call transfer_admin');

-- A player
reset role;
select tests.act_as('00000000-0000-0000-0000-0000000010d2');
select throws_ok($$select make_admin('00000000-0000-0000-0000-0000000010a1', '00000000-0000-0000-0000-0000000010d2')$$, '42501', 'admin only', 'a player cannot make themselves admin');
select throws_ok($$select remove_admin('00000000-0000-0000-0000-0000000010a1', '00000000-0000-0000-0000-0000000010d1')$$, '42501', 'admin only', 'a player cannot remove an admin');
select throws_ok($$select transfer_admin('00000000-0000-0000-0000-0000000010a1', '00000000-0000-0000-0000-0000000010d2')$$, '42501', null, 'a player cannot transfer admin');

-- An admin of another group
reset role;
select tests.act_as('00000000-0000-0000-0000-0000000010d3');
select throws_ok($$select make_admin('00000000-0000-0000-0000-0000000010a1', '00000000-0000-0000-0000-0000000010d2')$$, '42501', 'admin only', 'an admin of another group cannot make admins here');
select throws_ok($$select remove_admin('00000000-0000-0000-0000-0000000010a1', '00000000-0000-0000-0000-0000000010d1')$$, '42501', 'admin only', 'an admin of another group cannot remove admins here');
select throws_ok($$select transfer_admin('00000000-0000-0000-0000-0000000010a1', '00000000-0000-0000-0000-0000000010d2')$$, '42501', null, 'an admin of another group cannot transfer admin here');

-- The group's admin
reset role;
select tests.act_as('00000000-0000-0000-0000-0000000010d1');
select lives_ok($$select make_admin('00000000-0000-0000-0000-0000000010a1', '00000000-0000-0000-0000-0000000010d2')$$, 'the group''s admin makes a player admin');
select is((select role::text from group_members where group_id = '00000000-0000-0000-0000-0000000010a1' and player_id = '00000000-0000-0000-0000-0000000010d2'), 'admin', 'the player is now an admin');
select lives_ok($$select remove_admin('00000000-0000-0000-0000-0000000010a1', '00000000-0000-0000-0000-0000000010d2')$$, 'the group''s admin removes an admin');
select is((select role::text from group_members where group_id = '00000000-0000-0000-0000-0000000010a1' and player_id = '00000000-0000-0000-0000-0000000010d2'), 'player', 'the removed admin is a player again');
select throws_ok($$select make_admin('00000000-0000-0000-0000-0000000010a1', '00000000-0000-0000-0000-0000000010d6')$$, 'P0001', 'not an active member of this group', 'only a member of the group can be made admin');
select throws_ok($$select remove_admin('00000000-0000-0000-0000-0000000010a1', '00000000-0000-0000-0000-0000000010d1')$$, 'P0001', 'A group needs at least one admin.', 'the last admin cannot be removed');

-- A Dev makes and removes admins anywhere, but has no admin role of their own to hand over
reset role;
select tests.act_as('00000000-0000-0000-0000-0000000010d4');
select lives_ok($$select make_admin('00000000-0000-0000-0000-0000000010a1', '00000000-0000-0000-0000-0000000010d5')$$, 'a Dev makes an admin in any group');
select lives_ok($$select remove_admin('00000000-0000-0000-0000-0000000010a1', '00000000-0000-0000-0000-0000000010d5')$$, 'a Dev removes an admin in any group');
select throws_ok($$select transfer_admin('00000000-0000-0000-0000-0000000010a1', '00000000-0000-0000-0000-0000000010d2')$$, '42501', 'only an active admin of this group can transfer admin', 'a Dev with no admin row cannot transfer admin');

-- Hand-over by the group's admin
reset role;
select tests.act_as('00000000-0000-0000-0000-0000000010d1');
select throws_ok($$select transfer_admin('00000000-0000-0000-0000-0000000010a1', '00000000-0000-0000-0000-0000000010d6')$$, 'P0001', 'not an active member of this group', 'admin cannot be transferred to someone outside the group');
select is(
  (select string_agg(player_id::text, ',') from group_members where group_id = '00000000-0000-0000-0000-0000000010a1' and role = 'admin'),
  '00000000-0000-0000-0000-0000000010d1', 'after the refused transfer nothing changed'
);
select lives_ok($$select transfer_admin('00000000-0000-0000-0000-0000000010a1', '00000000-0000-0000-0000-0000000010d2')$$, 'the group''s admin transfers admin to a member');

reset role;
select is(
  (select string_agg(player_id::text, ',') from group_members where group_id = '00000000-0000-0000-0000-0000000010a1' and role = 'admin'),
  '00000000-0000-0000-0000-0000000010d2', 'after the transfer the new admin is the only admin'
);
select is(
  (select role::text || ' ' || active::text from group_members where group_id = '00000000-0000-0000-0000-0000000010a1' and player_id = '00000000-0000-0000-0000-0000000010d1'),
  'player true', 'the old admin is now an active player'
);

select * from finish();
rollback;
