/* DDL and template delta 2026-12-24: applications with a login (see AppAccess and doc/metadata-authoring-guide.md).
 *
 *  - APPLICATION.ACCESS_CODE and APPLICATION_PAGE.ACCESS_CODE, ACCESS_ROLE: who may open the pages.
 *    Existing applications stay public.
 *  - APPLICATION_USER and APPLICATION_USER_ROLE: the users of an application.
 *  - Template -32000: field for a new password.
 *
 * Re-runnable. ddl.sql and setup-backend.sql have the same content for fresh databases.
 */

START TRANSACTION;

alter table APPLICATION add column if not exists ACCESS_CODE character varying(10) not null default 'PUBLIC';
alter table APPLICATION drop constraint if exists APPLICATION_ACCESS;
alter table APPLICATION add constraint APPLICATION_ACCESS check (ACCESS_CODE in ('PUBLIC', 'LOGIN'));

-- Null: as the application.
alter table APPLICATION_PAGE add column if not exists ACCESS_CODE character varying(10);
alter table APPLICATION_PAGE add column if not exists ACCESS_ROLE character varying(100);
alter table APPLICATION_PAGE drop constraint if exists APPLICATION_PAGE_ACCESS;
alter table APPLICATION_PAGE add constraint APPLICATION_PAGE_ACCESS
  check (coalesce(ACCESS_CODE, 'PUBLIC') in ('PUBLIC', 'LOGIN', 'ROLE') and (ACCESS_CODE is not distinct from 'ROLE') = (ACCESS_ROLE is not null));

-- The users of an application with a login. PASSWORD_HASH is only ever written from a field with template
-- -32000, which hashes what was entered.
create table if not exists APPLICATION_USER
(
  ID bigint primary key,
  APPLICATION_ID bigint not null references APPLICATION(ID) on delete cascade,
  USERNAME character varying(100) not null,
  PASSWORD_HASH character varying(100) not null constraint APPLICATION_USER_HASHED check (PASSWORD_HASH ~ '^\{bcrypt\}\$2[aby]?\$\d\d\$[./0-9A-Za-z]{53}$'),
  ACTIVE character varying(1) not null default 'Y' constraint APPLICATION_USER_ACTIVE check (ACTIVE in ('Y', 'N'))
);

create unique index if not exists APPLICATION_USER_NAME on APPLICATION_USER (APPLICATION_ID, lower(USERNAME));

create table if not exists APPLICATION_USER_ROLE
(
  USER_ID bigint not null references APPLICATION_USER(ID) on delete cascade,
  ROLE_NAME character varying(100) not null
);

create unique index if not exists APPLICATION_USER_ROLE_NAME on APPLICATION_USER_ROLE (USER_ID, lower(ROLE_NAME));

create sequence if not exists application_user_seq start 1;

insert into template (id, parent_id, description, class_name, source) values
(-32000, null, 'Input Item - New password (stored as a hash)', 'org.awiki.kamikaze.summit.dto.render.FieldDto', '<div class="field">##__LABEL-LEFT__##<input type="password" name="##__NAME__##" id="##__ID__##" autocomplete="new-password" />##__LABEL-RIGHT__##</div>')
on conflict (id) do update set description = excluded.description, class_name = excluded.class_name, source = excluded.source;

commit;
