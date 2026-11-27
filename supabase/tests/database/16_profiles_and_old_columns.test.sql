-- T-69, phase 3: who can read profiles, and the old per-person columns are gone.
--
-- Cast (ids end in b1..b4), two groups g1 and g2:
--   b1 admin of g1   b2 player in g1   b3 player in g2   b4 Dev
begin;
select plan(10);

-- Set-up, as the database owner
select tests.create_user('00000000-0000-0000-0000-0000000007b1', 'a1@test.local',  '{"full_name":"Admin One"}');
select tests.create_user('00000000-0000-0000-0000-0000000007b2', 'p2@test.local',  '{"full_name":"Player Two"}');
select tests.create_user('00000000-0000-0000-0000-0000000007b3', 'p3@test.local',  '{"full_name":"Player Three"}');
select tests.create_user('00000000-0000-0000-0000-0000000007b4', 'dev@test.local', '{"full_name":"Dev"}');

update profiles set is_dev = true where id = '00000000-0000-0000-0000-0000000007b4';

insert into groups (id, name) values
  ('00000000-0000-0000-0000-0000000007a1', 'Group one'),
  ('00000000-0000-0000-0000-0000000007a2', 'Group two');

insert into group_members (group_id, player_id, role) values
  ('00000000-0000-0000-0000-0000000007a1', '00000000-0000-0000-0000-0000000007b1', 'admin'),
  ('00000000-0000-0000-0000-0000000007a1', '00000000-0000-0000-0000-0000000007b2', 'player'),
  ('00000000-0000-0000-0000-0000000007a2', '00000000-0000-0000-0000-0000000007b3', 'player');

-- The admin of g1 reads their own group's profiles, not another group's
select tests.act_as('00000000-0000-0000-0000-0000000007b1');
select is((select count(*)::int from profiles where id = '00000000-0000-0000-0000-0000000007b2'), 1, 'a group admin reads the profile of a member of their group');
select is((select count(*)::int from profiles where id = '00000000-0000-0000-0000-0000000007b3'), 0, 'a group admin cannot read the profile of another group''s player');
select throws_ok(
  $$update profiles set full_name = 'Renamed' where id = '00000000-0000-0000-0000-0000000007b2'$$,
  '42501', null, 'a group admin cannot edit a profile directly'
);

-- The Dev reads every profile
reset role;
select tests.act_as('00000000-0000-0000-0000-0000000007b4');
select is((select count(*)::int from profiles where id in ('00000000-0000-0000-0000-0000000007b2', '00000000-0000-0000-0000-0000000007b3')), 2, 'a Dev reads every profile');

-- The per-person columns moved to group_members
reset role;
select hasnt_column('public', 'profiles', 'role',     'profiles no longer has role');
select hasnt_column('public', 'profiles', 'plays',    'profiles no longer has plays');
select hasnt_column('public', 'profiles', 'stars',    'profiles no longer has stars');
select hasnt_column('public', 'profiles', 'position', 'profiles no longer has position');
select hasnt_column('public', 'profiles', 'active',   'profiles no longer has active');
select hasnt_function('public', 'guard_profile_columns', 'the old profile guard function is gone');

select * from finish();
rollback;
