/* Summit IDE (application -20000) - Page 12: who may open an application, and its users.
 *
 * /run/-20000/-32000?applicationId=<applicationId>              access, users and pages of an application
 * /run/-20000/-32100?pageParams=id:0,applicationId:<id>         (create a user)
 * /run/-20000/-32100?pageParams=id:<userId>                     (edit a user)
 * /run/-20000/-32200?pageParams=id:<application_page id>        access to one page
 *
 * Linked from the application form (p2). The rules are applied by AppAccess. Passwords reach these
 * sources as a hash only: their field has template -32000. Needs ddl-app-login-20261224.sql.
 */

START TRANSACTION;

-- The IDE has a login of its own, summit.ide.access.
create or replace function summit_ide_assert_has_users(p_application_id bigint) returns void
language plpgsql as $fn$
begin
  if p_application_id in (-20000, -10000, -1) then
    raise exception 'This application belongs to the Summit IDE. Set summit.ide.access to protect it.';
  end if;
  if not exists (select 1 from application where id = p_application_id) then
    raise exception 'This application no longer exists.';
  end if;
end
$fn$;

create or replace function summit_ide_save_application_access(p_application_id text, p_access text) returns text
language plpgsql as $fn$
begin
  if p_access not in ('PUBLIC', 'LOGIN') then
    raise exception 'Choose who can open the application.';
  end if;
  perform summit_ide_assert_has_users(p_application_id::bigint);
  update application set access_code = p_access where id = p_application_id::bigint and access_code <> p_access;
  return p_application_id;
end
$fn$;

-- p_id: APPLICATION_PAGE. p_access: APPLICATION for the setting of the application.
create or replace function summit_ide_save_page_access(p_id text, p_access text, p_role text) returns text
language plpgsql as $fn$
declare
  v_application bigint;
  v_role text := nullif(trim(p_role), '');
begin
  select application_id into v_application from application_page where id::text = p_id;
  if v_application is null then
    raise exception 'This page is no longer in the application.';
  end if;
  perform summit_ide_assert_has_users(v_application);
  if p_access not in ('APPLICATION', 'PUBLIC', 'LOGIN', 'ROLE') then
    raise exception 'Choose who can open the page.';
  end if;
  if p_access = 'ROLE' and v_role is null then
    raise exception 'Enter the role that users need to open this page.';
  end if;
  if p_access <> 'ROLE' and v_role is not null then
    raise exception 'A role only counts for "Users with a role". Choose that, or clear the role.';
  end if;
  if v_role like '%,%' then
    raise exception 'Enter one role. To let several kinds of users in, give them all a role for this page.';
  end if;
  update application_page set access_code = nullif(p_access, 'APPLICATION'), access_role = v_role where id::text = p_id;
  return p_id;
end
$fn$;

-- Creates or updates a user. Returns the id. A blank password keeps the present one.
create or replace function summit_ide_save_application_user(p_id text, p_application_id text, p_username text, p_password_hash text, p_roles text, p_active text)
returns text language plpgsql as $fn$
declare
  v_application bigint;
  v_name text := trim(p_username);
  v_hash text := nullif(p_password_hash, '');
  v_id bigint;
begin
  select id, application_id into v_id, v_application from application_user where id::text = p_id;
  if v_id is null and p_id <> '0' then
    raise exception 'This user no longer exists.';
  end if;
  v_application := coalesce(v_application, p_application_id::bigint);
  perform summit_ide_assert_has_users(v_application);
  if v_name = '' or length(v_name) > 100 or v_name ~ '[[:cntrl:]]' then
    raise exception 'User Name must have 1 to 100 characters.';
  end if;
  if exists (select 1 from application_user where application_id = v_application and lower(username) = lower(v_name) and id is distinct from v_id) then
    raise exception 'This application already has a user %.', v_name;
  end if;
  if exists (select 1 from unnest(summit_ide_split(p_roles)) r where length(r) > 100) then
    raise exception 'A role can have at most 100 characters.';
  end if;
  if v_id is null then
    if v_hash is null then
      raise exception 'Password is required.';
    end if;
    v_id := summit_ide_next_id('application_user');
    insert into application_user (id, application_id, username, password_hash, active) values (v_id, v_application, v_name, v_hash, p_active);
  else
    update application_user set username = v_name, password_hash = coalesce(v_hash, password_hash), active = p_active where id = v_id;
  end if;
  delete from application_user_role where user_id = v_id;
  insert into application_user_role (user_id, role_name)
  select distinct on (lower(r)) v_id, r from unnest(summit_ide_split(p_roles)) r where r <> '' order by lower(r), r;
  return v_id::text;
end
$fn$;

create or replace function summit_ide_access_text(p_access text, p_role text) returns text
language sql immutable as $fn$
  select case p_access when 'PUBLIC' then 'Everyone' when 'LOGIN' then 'Any user' when 'ROLE' then 'Users with the role ' || p_role else 'Nobody' end
$fn$;

/* The pages of an application and who can open them. Must agree with AppAccess: a page is also
 * subject to the settings of the other applications it is in, and of pages that share a region with it.
 */
create or replace function summit_ide_page_access(p_application_id bigint)
returns table (id bigint, page_num bigint, page text, access text, also text) language sql stable as $fn$
  select ap.id, ap.page_num, coalesce(p.name, 'Page ' || p.id),
         case when ap.access_code is null then 'As the application: ' else '' end
           || summit_ide_access_text(coalesce(ap.access_code, a.access_code), ap.access_role),
         (select string_agg(distinct coalesce(op.name, 'Page ' || op.id) || case when o.application_id <> ap.application_id then ' in ' || coalesce(oa.name, 'application ' || oa.id) else '' end
                   || ' (' || summit_ide_access_text(coalesce(o.access_code, oa.access_code), o.access_role) || ')', ', ')
            from application_page o join application oa on oa.id = o.application_id join page op on op.id = o.page_id
           where o.id <> ap.id and coalesce(o.access_code, oa.access_code) <> 'PUBLIC'
             and (coalesce(o.access_code, oa.access_code), coalesce(o.access_role, ''), o.application_id)
                 is distinct from (coalesce(ap.access_code, a.access_code), coalesce(ap.access_role, ''), ap.application_id)
             and (o.page_id = ap.page_id or exists (select 1 from page_region mine join page_region other on other.region_id = mine.region_id
                                                     where mine.page_id = ap.page_id and other.page_id = o.page_id)))
    from application_page ap join application a on a.id = ap.application_id join page p on p.id = ap.page_id
   where ap.application_id = p_application_id
$fn$;

---------------------------------------------------------------------------
-- Metadata: ids -32899..-32000. Template -32000 is not one of them.
---------------------------------------------------------------------------

delete from validation_conditional where id between -32899 and -32000;
delete from validation where id between -32899 and -32000;
delete from page_processing_conditional where id between -32899 and -32000;
delete from page_processing_source_select where id between -32899 and -32000;
delete from page_processing_source where id between -32899 and -32000;
delete from page_processing where id between -32899 and -32000;
delete from field_conditional where id between -32899 and -32000;
delete from conditional where id between -32899 and -32000;
delete from field_label where id between -32899 and -32000;
delete from label where id between -32899 and -32000;
delete from field_source where id between -32899 and -32000;
delete from region_field where id between -32899 and -32000;
delete from field where id between -32899 and -32000;
delete from region_source where id between -32899 and -32000;
delete from page_region where id between -32899 and -32000;
delete from region where id between -32899 and -32000;
delete from source where id between -32899 and -32000;
delete from page_breadcrumb where id between -32899 and -32000;
delete from application_page where id between -32899 and -32000;
delete from page where id between -32899 and -32000;

insert into page (id, template_id, name) values
  (-32000, -100, 'Users and access'),
  (-32100, -100, 'User'),
  (-32200, -100, 'Page access');

insert into application_page (id, application_id, page_id, page_num) values
  (-32000, -20000, -32000, 25),
  (-32100, -20000, -32100, 26),
  (-32200, -20000, -32200, 27);

insert into source (id, source) values
  (-32010, 'select u.id as _id, u.username as "User name", (select string_agg(r.role_name, '', '' order by lower(r.role_name)) from application_user_role r where r.user_id = u.id) as "Roles", case u.active when ''Y'' then ''Yes'' else ''No'' end as "Can log in" from application_user u where u.application_id = CAST(:applicationId as BIGINT) order by lower(u.username)'),
  (-32020, 'select id as _id, page_num as "Page number", page as "Page", access as "Open to", also as "Also needs" from summit_ide_page_access(CAST(:applicationId as BIGINT)) order by page_num, id'),
  (-32030, 'select a.access_code, (select o.run_url from application_page ap, summit_ide_page_overview(CAST(ap.page_id as VARCHAR), CAST(a.id as VARCHAR)) o where ap.application_id = a.id order by ap.page_num, ap.id limit 1) from application a where CAST(a.id as VARCHAR) = :applicationId'),
  (-32031, 'select summit_ide_save_application_access(:applicationId, :access_code)'),
  (-32032, '/run/-20000/-32000?applicationId=:applicationId'),
  (-32051, 'select ''true'' where :REQUEST = ''Update'''),
  (-32130, 'select u.id, u.application_id, u.username, (select string_agg(r.role_name, '', '' order by lower(r.role_name)) from application_user_role r where r.user_id = u.id), u.active from application_user u where CAST(u.id as VARCHAR) = :id'),
  (-32131, 'select summit_ide_save_application_user(''0'', :applicationId, :username, :password, :roles, :active)'),
  (-32132, 'select summit_ide_save_application_user(:id, :applicationId, :username, :password, :roles, :active)'),
  (-32133, 'delete from application_user where CAST(id as VARCHAR) = :id'),
  (-32134, '/run/-20000/-32000?applicationId=:applicationId'),
  (-32151, 'select ''true'' where :REQUEST = ''Save'''),
  (-32152, 'select ''true'' where :REQUEST = ''Update'''),
  (-32153, 'select ''true'' where :REQUEST = ''Delete'''),
  (-32170, 'select ''true'' where :REQUEST <> ''Delete'''),
  (-32171, 'select ''true'' where :REQUEST = ''Save'''),
  (-32230, 'select id, application_id, coalesce(access_code, ''APPLICATION''), access_role from application_page where CAST(id as VARCHAR) = :id'),
  (-32231, 'select summit_ide_save_page_access(:id, :access_code, :access_role)'),
  (-32232, '/run/-20000/-32000?applicationId=:applicationId'),
  (-32251, 'select ''true'' where :REQUEST = ''Update'''),
  (-32052, 'select 1 where exists (select 1 from application_page where application_id = :applicationId)'),
  (-32305, 'location.href=document.getElementById(''-32004'').value;'),
  (-32301, 'select * from (values (''PUBLIC'', ''Everyone, without logging in''), (''LOGIN'', ''Only its users, after logging in'')) t'),
  (-32302, 'select case when CAST(id as VARCHAR) in (''-20000'', ''-10000'', ''-1'') then ''This application belongs to the Summit IDE: summit.ide.access decides who can open it.'' when access_code = ''PUBLIC'' then ''Applies to every page that has no setting of its own below.'' when not exists (select 1 from application_user u where u.application_id = a.id and u.active = ''Y'') then ''Nobody can log in yet: create a user. Developers need one as well.'' else ''Users log in at /app-login/'' || id || ''. They are asked to when they open a page. This login does not open the Summit IDE, and that of the IDE does not open the application: create a user to try it.'' end from application a where CAST(id as VARCHAR) = :applicationId'),
  (-32311, '##__CONTEXTPATH__##/run/-20000/-32100?pageParams=id:'),
  (-32312, 'location.href=''##__CONTEXTPATH__##/run/-20000/-32100?pageParams=id:0,applicationId:'' + document.getElementById(''-32010'').value;'),
  (-32321, '##__CONTEXTPATH__##/run/-20000/-32200?pageParams=id:'),
  (-32322, 'Choose a page to give it a setting of its own. A page that shares a region with another page also needs what that page needs, shown under Also needs.'),
  (-32404, 'select case when exists (select 1 from application_user where CAST(id as VARCHAR) = :id) then ''Leave it blank to keep the current password. A new one logs the user out everywhere.'' else ''Required. At least 8 characters.'' end'),
  (-32406, 'select ''Names of your choice, separated by commas.'' || coalesce('' In use: '' || string_agg(distinct r, '', '') || ''.'', '''') from (select ur.role_name as r from application_user_role ur join application_user u on u.id = ur.user_id where CAST(u.application_id as VARCHAR) = coalesce((select CAST(x.application_id as VARCHAR) from application_user x where CAST(x.id as VARCHAR) = :id), :applicationId) union select ap.access_role from application_page ap where ap.access_role is not null and CAST(ap.application_id as VARCHAR) = coalesce((select CAST(x.application_id as VARCHAR) from application_user x where CAST(x.id as VARCHAR) = :id), :applicationId)) t'),
  (-32407, 'select * from (values (''Y'', ''Yes''), (''N'', ''No'')) t'),
  (-32410, 'Delete this user?'),
  (-32502, 'select * from (select ''APPLICATION'', ''As the application: '' || case a.access_code when ''PUBLIC'' then ''everyone'' else ''any user'' end from application_page ap join application a on a.id = ap.application_id where CAST(ap.id as VARCHAR) = :id union all values (''PUBLIC'', ''Everyone, without logging in''), (''LOGIN'', ''Any user''), (''ROLE'', ''Users with a role'')) t'),
  (-32504, 'select ''Only for users with a role: the name of that role.'' || coalesce('' Roles of the users: '' || string_agg(distinct ur.role_name, '', '') || ''.'', '' No user has a role yet.'') from application_page ap join application_user u on u.application_id = ap.application_id join application_user_role ur on ur.user_id = u.id where CAST(ap.id as VARCHAR) = :id'),
  (-32708, 'select 1 from application_user where id = :id'),
  (-32709, 'select 1 from application_user where id = :id'),
  (-32710, 'select 1 from application_user where id = :id');

insert into region (id, template_id, name, code_region_position, code_region_type, source_type_code) values
  (-32000, -103, 'Who can open the application', 'body1', 'Form', 'static'),
  (-32010, -200, 'Users', 'body1', 'Report', 'dml_report'),
  (-32020, -200, 'Access per page', 'body1', 'Report', 'dml_report'),
  (-32100, -103, 'User', 'body1', 'Form', 'static'),
  (-32200, -103, 'Page access', 'body1', 'Form', 'static');

insert into page_region (id, page_id, region_id, region_num) values
  (-32000, -32000, -32000, 1),
  (-32010, -32000, -32010, 2),
  (-32020, -32000, -32020, 3),
  (-32100, -32100, -32100, 1),
  (-32200, -32200, -32200, 1);

insert into region_source (id, region_id, source_id) values
  (-32010, -32010, -32010),
  (-32020, -32020, -32020);

insert into field (id, template_id, name, source_type_code, field_type_code, default_source_type_code) values
  (-32000, -60, 'applicationId', 'static', 'NUMBER', null),
  (-32001, -63, 'access_code', 'dml_select', 'DROPDOWN', null),
  (-32002, -90, 'help_access', 'dml_selcel', 'TEXT', null),
  (-32003, -80, 'Update', 'static', 'SUBMIT', null),
  (-32004, -60, 'open_url', 'static', 'TEXT', null),
  (-32005, -81, 'Open the application', 'static', 'SUBMIT', 'static'),
  (-32010, -60, 'applicationId', 'static', 'NUMBER', null),
  (-32011, -50, 'users-sprt-link', 'static', 'TEXT', 'static'),
  (-32012, -81, 'Create user', 'static', 'SUBMIT', 'static'),
  (-32020, -60, 'applicationId', 'static', 'NUMBER', null),
  (-32021, -50, 'pages-sprt-link', 'static', 'TEXT', 'static'),
  (-32022, -90, 'help_pages', 'static', 'TEXT', 'static'),
  (-32100, -60, 'id', 'static', 'NUMBER', null),
  (-32101, -60, 'applicationId', 'static', 'NUMBER', null),
  (-32102, -61, 'username', 'static', 'TEXT', null),
  (-32103, -32000, 'password', 'static', 'TEXT', null),
  (-32104, -90, 'help_password', 'dml_selcel', 'TEXT', null),
  (-32105, -61, 'roles', 'static', 'TEXT', null),
  (-32106, -90, 'help_roles', 'dml_selcel', 'TEXT', null),
  (-32107, -63, 'active', 'dml_select', 'DROPDOWN', null),
  (-32108, -80, 'Save', 'static', 'SUBMIT', null),
  (-32109, -80, 'Update', 'static', 'SUBMIT', null),
  (-32110, -83, 'Delete', 'static', 'SUBMIT', 'static'),
  (-32200, -60, 'id', 'static', 'NUMBER', null),
  (-32201, -60, 'applicationId', 'static', 'NUMBER', null),
  (-32202, -63, 'access_code', 'dml_select', 'DROPDOWN', null),
  (-32203, -61, 'access_role', 'static', 'TEXT', null),
  (-32204, -90, 'help_role', 'dml_selcel', 'TEXT', null),
  (-32205, -80, 'Update', 'static', 'SUBMIT', null);

update field set help_text = 'If you change it, rows of your tables that hold the old name keep it, and are no longer this user''s.' where id = -32102;

insert into region_field (id, region_id, field_id, field_num) values
  (-32000, -32000, -32000, 1),
  (-32001, -32000, -32001, 2),
  (-32002, -32000, -32002, 3),
  (-32003, -32000, -32003, 4),
  (-32004, -32000, -32004, 5),
  (-32005, -32000, -32005, 6),
  (-32010, -32010, -32010, 1),
  (-32011, -32010, -32011, 2),
  (-32012, -32010, -32012, 3),
  (-32020, -32020, -32020, 1),
  (-32021, -32020, -32021, 2),
  (-32022, -32020, -32022, 3),
  (-32100, -32100, -32100, 1),
  (-32101, -32100, -32101, 2),
  (-32102, -32100, -32102, 3),
  (-32103, -32100, -32103, 4),
  (-32104, -32100, -32104, 5),
  (-32105, -32100, -32105, 6),
  (-32106, -32100, -32106, 7),
  (-32107, -32100, -32107, 8),
  (-32108, -32100, -32108, 9),
  (-32109, -32100, -32109, 10),
  (-32110, -32100, -32110, 11),
  (-32200, -32200, -32200, 1),
  (-32201, -32200, -32201, 2),
  (-32202, -32200, -32202, 3),
  (-32203, -32200, -32203, 4),
  (-32204, -32200, -32204, 5),
  (-32205, -32200, -32205, 6);

insert into field_source (id, field_id, source_id, flag_default_value) values
  (-32001, -32001, -32301, 'N'),
  (-32002, -32002, -32302, 'N'),
  (-32005, -32005, -32305, 'Y'),
  (-32011, -32011, -32311, 'Y'),
  (-32012, -32012, -32312, 'Y'),
  (-32021, -32021, -32321, 'Y'),
  (-32022, -32022, -32322, 'Y'),
  (-32104, -32104, -32404, 'N'),
  (-32106, -32106, -32406, 'N'),
  (-32107, -32107, -32407, 'N'),
  (-32110, -32110, -32410, 'Y'),
  (-32202, -32202, -32502, 'N'),
  (-32204, -32204, -32504, 'N');

insert into label (id, template_id, label_type_code, text) values
  (-32001, -1000, 'LEFT_MAND', 'Open to'),
  (-32102, -1000, 'LEFT_MAND', 'User Name'),
  (-32103, -1000, 'LEFT_OPT', 'Password'),
  (-32105, -1000, 'LEFT_OPT', 'Roles'),
  (-32107, -1000, 'LEFT_OPT', 'Can log in'),
  (-32202, -1000, 'LEFT_MAND', 'Open to'),
  (-32203, -1000, 'LEFT_OPT', 'Role');

insert into field_label (id, field_id, label_id) values
  (-32001, -32001, -32001),
  (-32102, -32102, -32102),
  (-32103, -32103, -32103),
  (-32105, -32105, -32105),
  (-32107, -32107, -32107),
  (-32202, -32202, -32202),
  (-32203, -32203, -32203);

insert into conditional (id, source_id, source_type_code, conditional_type_code) values
  (-32708, -32708, 'dml_selcel', 'NOTEXISTS'),
  (-32709, -32709, 'dml_selcel', 'EXISTS'),
  (-32710, -32710, 'dml_selcel', 'EXISTS'),
  (-32051, -32051, 'dml_selcel', 'TEXT_TRUE'),
  (-32052, -32052, 'dml_selcel', 'EXISTS'),
  (-32151, -32151, 'dml_selcel', 'TEXT_TRUE'),
  (-32152, -32152, 'dml_selcel', 'TEXT_TRUE'),
  (-32153, -32153, 'dml_selcel', 'TEXT_TRUE'),
  (-32251, -32251, 'dml_selcel', 'TEXT_TRUE'),
  (-32170, -32170, 'dml_selcel', 'TEXT_TRUE'),
  (-32171, -32171, 'dml_selcel', 'TEXT_TRUE');

insert into field_conditional (id, field_id, conditional_id) values
  (-32005, -32005, -32052),
  (-32108, -32108, -32708),
  (-32109, -32109, -32709),
  (-32110, -32110, -32710);

insert into page_processing (id, page_id, processing_type_code, processing_num, success_message) values
  (-32000, -32000, 'RENDER_PG1', 1, null),
  (-32001, -32000, 'POST1', 1, 'Access updated.'),
  (-32002, -32000, 'BRANCH1', 1, null),
  (-32100, -32100, 'RENDER_PG1', 1, null),
  (-32101, -32100, 'POST1', 1, 'User created.'),
  (-32102, -32100, 'POST1', 2, 'User updated.'),
  (-32103, -32100, 'POST1', 3, 'User deleted.'),
  (-32104, -32100, 'BRANCH1', 1, null),
  (-32200, -32200, 'RENDER_PG1', 1, null),
  (-32201, -32200, 'POST1', 1, 'Access to the page updated.'),
  (-32202, -32200, 'BRANCH1', 1, null);

insert into page_processing_source (id, page_processing_id, source_id, source_type_code) values
  (-32000, -32000, -32030, 'dml_selrow'),
  (-32001, -32001, -32031, 'dml_selcel'),
  (-32002, -32002, -32032, 'static'),
  (-32100, -32100, -32130, 'dml_selrow'),
  (-32101, -32101, -32131, 'dml_selcel'),
  (-32102, -32102, -32132, 'dml_selcel'),
  (-32103, -32103, -32133, 'dml_modify'),
  (-32104, -32104, -32134, 'static'),
  (-32200, -32200, -32230, 'dml_selrow'),
  (-32201, -32201, -32231, 'dml_selcel'),
  (-32202, -32202, -32232, 'static');

insert into page_processing_source_select (id, page_processing_source_id, field_index, field_name) values
  (-32000, -32000, 0, 'access_code'),
  (-32010, -32000, 1, 'open_url'),
  (-32001, -32100, 0, 'id'),
  (-32002, -32100, 1, 'applicationId'),
  (-32003, -32100, 2, 'username'),
  (-32004, -32100, 3, 'roles'),
  (-32005, -32100, 4, 'active'),
  (-32006, -32200, 0, 'id'),
  (-32007, -32200, 1, 'applicationId'),
  (-32008, -32200, 2, 'access_code'),
  (-32009, -32200, 3, 'access_role');

insert into page_processing_conditional (id, page_processing_id, conditional_id) values
  (-32001, -32001, -32051),
  (-32101, -32101, -32151),
  (-32102, -32102, -32152),
  (-32103, -32103, -32153),
  (-32201, -32201, -32251);

insert into validation (id, page_id, name, validation_num, validation_type_code, field_name, error_message) values
  (-32100, -32100, 'username is filled in', 1, 'NOT_NULL', 'username', 'User Name is required.'),
  (-32101, -32100, 'password is filled in', 2, 'NOT_NULL', 'password', 'Password is required.');

insert into validation_conditional (id, validation_id, conditional_id) values
  (-32100, -32100, -32170),
  (-32101, -32101, -32171);

-- Users and access <- application form; the two forms <- users and access
insert into page_breadcrumb (id, page_id, parent_page_id, source) values
  (-32000, -32000, -21100, 'select ''Users and access'', (select CAST(x.id as VARCHAR) from application x where CAST(x.id as VARCHAR) = :applicationId) as "id"'),
  (-32100, -32100, -32000, 'select case when u.id is not null then u.username when coalesce(NULLIF(:id, ''''), ''0'') = ''0'' then ''New user'' else ''User not found'' end, coalesce(CAST(u.application_id as VARCHAR), (select CAST(x.id as VARCHAR) from application x where CAST(x.id as VARCHAR) = :applicationId)) as "applicationId" from (select 1) one left join application_user u on CAST(u.id as VARCHAR) = :id'),
  (-32200, -32200, -32000, 'select coalesce(p.name, ''Page '' || p.id, ''Page not found''), CAST(ap.application_id as VARCHAR) as "applicationId" from (select 1) one left join application_page ap on CAST(ap.id as VARCHAR) = :id left join page p on p.id = ap.page_id');

commit;
