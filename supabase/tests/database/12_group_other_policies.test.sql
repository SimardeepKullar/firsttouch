-- T-69, phase 3: groups, holidays, job_errors and push_subscriptions.
--
-- Cast (ids end in b1..b5), two groups g1 and g2:
--   b1 admin of g1   b2 player in g1   b3 admin of g2   b4 Dev   b5 in no group
begin;
select plan(14);

-- Set-up, as the database owner
select tests.create_user('00000000-0000-0000-0000-0000000003b1', 'a1@test.local',     '{"full_name":"Admin One"}');
select tests.create_user('00000000-0000-0000-0000-0000000003b2', 'p1@test.local',     '{"full_name":"Player One"}');
select tests.create_user('00000000-0000-0000-0000-0000000003b3', 'a2@test.local',     '{"full_name":"Admin Two"}');
select tests.create_user('00000000-0000-0000-0000-0000000003b4', 'dev@test.local',    '{"full_name":"Dev"}');
select tests.create_user('00000000-0000-0000-0000-0000000003b5', 'nobody@test.local', '{"full_name":"Nobody"}');

update profiles set is_dev = true where id = '00000000-0000-0000-0000-0000000003b4';

insert into groups (id, name) values
  ('00000000-0000-0000-0000-0000000003a1', 'Group one'),
  ('00000000-0000-0000-0000-0000000003a2', 'Group two');

insert into group_members (group_id, player_id, role) values
  ('00000000-0000-0000-0000-0000000003a1', '00000000-0000-0000-0000-0000000003b1', 'admin'),
  ('00000000-0000-0000-0000-0000000003a1', '00000000-0000-0000-0000-0000000003b2', 'player'),
  ('00000000-0000-0000-0000-0000000003a2', '00000000-0000-0000-0000-0000000003b3', 'admin');

insert into holidays (group_id, holiday_date, name) values ('00000000-0000-0000-0000-0000000003a1', '2031-05-19', 'Test Victoria Day');
insert into job_errors (source, detail) values ('t69-test', 'group policy test');
insert into push_subscriptions (player_id, endpoint, p256dh, auth)
values ('00000000-0000-0000-0000-0000000003b2', 'https://push.test/p1', 'x', 'y');

-- A player in g1: sees their own group only, can't change groups, can read holidays
select tests.act_as('00000000-0000-0000-0000-0000000003b2');
select is((select count(*)::int from groups where id = '00000000-0000-0000-0000-0000000003a1'), 1, 'a member sees their own group');
select is((select count(*)::int from groups where id = '00000000-0000-0000-0000-0000000003a2'), 0, 'a member does not see another group');
select throws_ok($$insert into groups (name) values ('Sneaky')$$, '42501', null, 'a member cannot create a group directly');
select throws_ok($$update groups set name = 'Renamed' where id = '00000000-0000-0000-0000-0000000003a1'$$, '42501', null, 'a member cannot rename a group directly');
select is((select count(*)::int from holidays where holiday_date = '2031-05-19'), 1, 'a member can read holidays');

-- Someone in no group
reset role;
select tests.act_as('00000000-0000-0000-0000-0000000003b5');
select is((select count(*)::int from groups), 0, 'someone in no group sees no groups');

-- The admin of g2: no say over g1's holidays, job errors, or g1's subscriptions
reset role;
select tests.act_as('00000000-0000-0000-0000-0000000003b3');
select is_empty($$update holidays set active = false where holiday_date = '2031-05-19' returning holiday_date$$, 'a group admin cannot change another group''s holidays');
select throws_ok($$insert into holidays (group_id, holiday_date, name) values ('00000000-0000-0000-0000-0000000003a2', '2031-09-01', 'Sneaky day')$$, '42501', null, 'a group admin cannot add a holiday directly');
select is((select count(*)::int from job_errors), 0, 'a group admin cannot read job_errors');
select is((select count(*)::int from push_subscriptions), 0, 'an admin of g2 cannot read a g1 player''s push subscription');

-- The admin of g1
reset role;
select tests.act_as('00000000-0000-0000-0000-0000000003b1');
select is((select count(*)::int from push_subscriptions where player_id = '00000000-0000-0000-0000-0000000003b2'), 1, 'an admin reads the push subscriptions of their own group''s players');

-- The Dev
reset role;
select tests.act_as('00000000-0000-0000-0000-0000000003b4');
select isnt_empty($$update holidays set active = false where holiday_date = '2031-05-19' returning holiday_date$$, 'a Dev can change the holiday list');
select is((select count(*)::int from job_errors where source = 't69-test'), 1, 'a Dev can read job_errors');
select is((select count(*)::int from groups where id in ('00000000-0000-0000-0000-0000000003a1', '00000000-0000-0000-0000-0000000003a2')), 2, 'a Dev sees every group');

select * from finish();
rollback;
