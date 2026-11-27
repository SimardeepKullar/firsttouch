-- T-69, phase 4: who can read and change group_members. Admins see and change
-- only their own group's rows; players see nothing; nobody inserts or deletes directly.
--
-- Cast (ids end in b1..b4), two groups g1 and g2:
--   b1 admin of g1   b2 player in both (3 stars in g1, 2 stars in g2)
--   b3 admin of g2   b4 Dev
begin;
select plan(12);

select tests.create_user('00000000-0000-0000-0000-0000000008b1', 'a1@test.local',  '{"full_name":"Admin One"}');
select tests.create_user('00000000-0000-0000-0000-0000000008b2', 'p2@test.local',  '{"full_name":"Player Two"}');
select tests.create_user('00000000-0000-0000-0000-0000000008b3', 'a2@test.local',  '{"full_name":"Admin Two"}');
select tests.create_user('00000000-0000-0000-0000-0000000008b4', 'dev@test.local', '{"full_name":"Dev"}');

update profiles set is_dev = true where id = '00000000-0000-0000-0000-0000000008b4';

insert into groups (id, name) values
  ('00000000-0000-0000-0000-0000000008a1', 'Group one'),
  ('00000000-0000-0000-0000-0000000008a2', 'Group two');

insert into group_members (group_id, player_id, role, stars) values
  ('00000000-0000-0000-0000-0000000008a1', '00000000-0000-0000-0000-0000000008b1', 'admin',  3),
  ('00000000-0000-0000-0000-0000000008a1', '00000000-0000-0000-0000-0000000008b2', 'player', 3),
  ('00000000-0000-0000-0000-0000000008a2', '00000000-0000-0000-0000-0000000008b2', 'player', 2),
  ('00000000-0000-0000-0000-0000000008a2', '00000000-0000-0000-0000-0000000008b3', 'admin',  3);

select tests.act_as('00000000-0000-0000-0000-0000000008b1');
select is((select count(*)::int from group_members where group_id = '00000000-0000-0000-0000-0000000008a1'), 2, 'an admin reads the members of their own group');
select is((select count(*)::int from group_members where group_id = '00000000-0000-0000-0000-0000000008a2'), 0, 'an admin cannot read another group''s members');
select isnt_empty(
  $$update group_members set stars = 5 where group_id = '00000000-0000-0000-0000-0000000008a1' and player_id = '00000000-0000-0000-0000-0000000008b2' returning player_id$$,
  'an admin can change stars in their own group'
);
select is_empty(
  $$update group_members set stars = 1 where group_id = '00000000-0000-0000-0000-0000000008a2' and player_id = '00000000-0000-0000-0000-0000000008b2' returning player_id$$,
  'an admin cannot change stars in another group'
);
select is((select stars::int from group_members where group_id = '00000000-0000-0000-0000-0000000008a1' and player_id = '00000000-0000-0000-0000-0000000008b2'), 5, 'the change shows in their group');
select throws_ok(
  $$insert into group_members (group_id, player_id) values ('00000000-0000-0000-0000-0000000008a1', '00000000-0000-0000-0000-0000000008b3')$$,
  '42501', null, 'an admin cannot add a member directly'
);
select throws_ok(
  $$delete from group_members where group_id = '00000000-0000-0000-0000-0000000008a1' and player_id = '00000000-0000-0000-0000-0000000008b2'$$,
  '42501', null, 'an admin cannot delete a member directly'
);

reset role;
select is((select stars::int from group_members where group_id = '00000000-0000-0000-0000-0000000008a2' and player_id = '00000000-0000-0000-0000-0000000008b2'), 2, 'stars are per group: still 2 in g2');

select tests.act_as('00000000-0000-0000-0000-0000000008b2');
select is((select count(*)::int from group_members), 0, 'a player reads no group_members rows');
select is_empty(
  $$update group_members set stars = 5 where player_id = '00000000-0000-0000-0000-0000000008b2' returning group_id$$,
  'a player cannot change their own stars'
);

reset role;
select tests.act_as('00000000-0000-0000-0000-0000000008b4');
select is((select count(*)::int from group_members where group_id in ('00000000-0000-0000-0000-0000000008a1', '00000000-0000-0000-0000-0000000008a2')), 4, 'a Dev reads every group''s members');
select isnt_empty(
  $$update group_members set stars = 1 where group_id = '00000000-0000-0000-0000-0000000008a2' and player_id = '00000000-0000-0000-0000-0000000008b2' returning player_id$$,
  'a Dev can change stars in any group'
);

select * from finish();
rollback;
