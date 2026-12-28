/* Summit IDE (application -20000): navigation and breadcrumbs.
 *
 * ID block: -30000..-30099. Re-runnable: deletes its own rows first.
 *
 * The page files (summitdev-*-ide-p*.sql) can be reloaded without reloading this one:
 * these rows are only deleted with a page that is still gone at the end of a transaction.
 *
 * The breadcrumb follows the drill-down:
 *   Applications > (application) > Pages > (page overview) > (region) > Fields > (field)
 * Page settings, processing and validations are below the page overview as well.
 * A form gets either the id of its row, or id:0 and the id of its parent (create mode).
 * The parent's id is null if that row does not exist, which leaves the parent out of the
 * trail. A row can have several parents (a shared page or region): the one passed wins.
 */

START TRANSACTION;

delete from navigation_entry where id between -30099 and -30000;
delete from page_breadcrumb where id between -30099 and -30000;

insert into navigation_entry (id, application_id, navigation_num, label, page_id) values
  (-30000, -20000, 10, 'Applications', -21000);

insert into page_breadcrumb (id, page_id, parent_page_id, source) values
  -- Application form <- Applications
  (-30000, -21100, -21000,
   'select case when a.id is not null then coalesce(NULLIF(trim(a.name), ''''), ''Application '' || a.application_num) when coalesce(NULLIF(:id, ''''), ''0'') = ''0'' then ''New application'' else ''Application not found'' end from (select 1) one left join application a on CAST(a.id as VARCHAR) = :id'),
  -- Pages <- application form
  (-30001, -20002, -21100,
   'select ''Pages'', (select CAST(x.id as VARCHAR) from application x where CAST(x.id as VARCHAR) = :applicationId) as "id"'),
  -- Page overview <- pages. A new page has no id here, which leaves the overview out.
  (-30002, -28000, -20002,
   'select case when p.id is not null then coalesce(NULLIF(trim(p.name), ''''), ''Page '' || p.id) else ''Page not found'' end, coalesce((select CAST(l.application_id as VARCHAR) from application_page l where l.page_id = p.id order by case when CAST(l.application_id as VARCHAR) = :applicationId then 0 else 1 end, l.application_id limit 1), (select CAST(x.id as VARCHAR) from application x where CAST(x.id as VARCHAR) = :applicationId)) as "applicationId" from (select 1) one left join page p on CAST(p.id as VARCHAR) = :id'),
  -- Page form <- page overview
  (-30007, -20102, -28000,
   'select case when p.id is not null then ''Page settings'' when coalesce(NULLIF(:id, ''''), ''0'') = ''0'' then ''New page'' else ''Page not found'' end, CAST(p.id as VARCHAR) as "id", coalesce((select CAST(l.application_id as VARCHAR) from application_page l where l.page_id = p.id order by case when CAST(l.application_id as VARCHAR) = :applicationId then 0 else 1 end, l.application_id limit 1), (select CAST(x.id as VARCHAR) from application x where CAST(x.id as VARCHAR) = :applicationId)) as "applicationId" from (select 1) one left join page p on CAST(p.id as VARCHAR) = :id'),
  -- Regions <- page overview
  (-30003, -23000, -28000,
   'select ''Regions'', (select CAST(x.id as VARCHAR) from page x where CAST(x.id as VARCHAR) = :pageId) as "id"'),
  -- Region form <- page overview
  (-30004, -23100, -28000,
   'select case when r.id is not null then coalesce(NULLIF(trim(r.name), ''''), ''Region '' || r.id) when coalesce(NULLIF(:id, ''''), ''0'') = ''0'' then ''New region'' else ''Region not found'' end, q.page_id as "id", coalesce((select CAST(l.application_id as VARCHAR) from application_page l where CAST(l.page_id as VARCHAR) = q.page_id order by case when CAST(l.application_id as VARCHAR) = :applicationId then 0 else 1 end, l.application_id limit 1), (select CAST(x.id as VARCHAR) from application x where CAST(x.id as VARCHAR) = :applicationId)) as "applicationId" from (select 1) one left join region r on CAST(r.id as VARCHAR) = :id left join lateral (select coalesce((select CAST(l.page_id as VARCHAR) from page_region l where l.region_id = r.id order by case when CAST(l.page_id as VARCHAR) = :pageId then 0 else 1 end, l.page_id limit 1), (select CAST(x.id as VARCHAR) from page x where CAST(x.id as VARCHAR) = :pageId)) as page_id) q on true'),
  -- Processing form <- page overview
  (-30008, -28100, -28000,
   'select case when pp.id is not null then ''Processing'' when coalesce(NULLIF(:id, ''''), ''0'') = ''0'' then ''New processing'' else ''Processing not found'' end, coalesce(CAST(pp.page_id as VARCHAR), (select CAST(x.id as VARCHAR) from page x where CAST(x.id as VARCHAR) = :pageId)) as "id" from (select 1) one left join page_processing pp on CAST(pp.id as VARCHAR) = :id'),
  -- Validation form <- page overview
  (-30009, -28200, -28000,
   'select case when v.id is not null then v.name when coalesce(NULLIF(:id, ''''), ''0'') = ''0'' then ''New validation'' else ''Validation not found'' end, coalesce(CAST(v.page_id as VARCHAR), (select CAST(x.id as VARCHAR) from page x where CAST(x.id as VARCHAR) = :pageId)) as "id" from (select 1) one left join validation v on CAST(v.id as VARCHAR) = :id'),
  -- Navigation <- application form
  (-30010, -28300, -21100,
   'select ''Navigation'', (select CAST(x.id as VARCHAR) from application x where CAST(x.id as VARCHAR) = :applicationId) as "id"'),
  -- Navigation entry form <- navigation
  (-30011, -28400, -28300,
   'select case when e.id is not null then e.label when coalesce(NULLIF(:id, ''''), ''0'') = ''0'' then ''New entry'' else ''Entry not found'' end, coalesce(CAST(e.application_id as VARCHAR), (select CAST(x.id as VARCHAR) from application x where CAST(x.id as VARCHAR) = :applicationId)) as "applicationId" from (select 1) one left join navigation_entry e on CAST(e.id as VARCHAR) = :id'),
  -- Fields <- region form
  (-30005, -24000, -23100,
   'select ''Fields'', (select CAST(x.id as VARCHAR) from region x where CAST(x.id as VARCHAR) = :regionId) as "id"'),
  -- Field form <- fields
  (-30006, -24100, -24000,
   'select case when f.id is not null then coalesce(NULLIF(trim(f.name), ''''), ''Field '' || f.id) when coalesce(NULLIF(:id, ''''), ''0'') = ''0'' then ''New field'' else ''Field not found'' end, coalesce((select CAST(l.region_id as VARCHAR) from region_field l where l.field_id = f.id order by case when CAST(l.region_id as VARCHAR) = :regionId then 0 else 1 end, l.region_id limit 1), (select CAST(x.id as VARCHAR) from region x where CAST(x.id as VARCHAR) = :regionId)) as "regionId" from (select 1) one left join field f on CAST(f.id as VARCHAR) = :id');

commit;
