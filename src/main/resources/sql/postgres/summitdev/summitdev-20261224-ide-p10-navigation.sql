/* Summit IDE (application -20000): navigation and breadcrumbs.
 *
 * ID block: -30000..-30099. Re-runnable: deletes its own rows first.
 *
 * The page files (summitdev-*-ide-p*.sql) can be reloaded without reloading this one:
 * these rows are only deleted with a page that is still gone at the end of a transaction.
 *
 * The breadcrumb follows the drill-down:
 *   Applications > (application) > Pages > (page) > Regions > (region) > Fields > (field)
 * A form gets either the id of its row, or id:0 and the id of its parent (create mode).
 */

START TRANSACTION;

delete from navigation_entry where id between -30099 and -30000;
delete from page_breadcrumb where id between -30099 and -30000;

insert into navigation_entry (id, application_id, navigation_num, label, page_id) values
  (-30000, -20000, 10, 'Applications', -21000);

insert into page_breadcrumb (id, page_id, parent_page_id, source) values
  -- Application form <- Applications
  (-30000, -21100, -21000,
   'select case when a.id is null then ''New application'' else coalesce(a.name, ''Application '' || a.application_num) end from (select 1) one left join application a on CAST(a.id as VARCHAR) = :id'),
  -- Pages <- application form
  (-30001, -20002, -21100,
   'select ''Pages'', CAST(:applicationId as VARCHAR) as "id"'),
  -- Page form <- pages
  (-30002, -20102, -20002,
   'select case when p.id is null then ''New page'' else coalesce(p.name, ''Page '' || p.id) end, coalesce((select CAST(min(ap.application_id) as VARCHAR) from application_page ap where ap.page_id = p.id), :applicationId) as "applicationId" from (select 1) one left join page p on CAST(p.id as VARCHAR) = :id'),
  -- Regions <- page form
  (-30003, -23000, -20102,
   'select ''Regions'', CAST(:pageId as VARCHAR) as "id"'),
  -- Region form <- regions
  (-30004, -23100, -23000,
   'select case when r.id is null then ''New region'' else coalesce(r.name, ''Region '' || r.id) end, coalesce((select CAST(min(pr.page_id) as VARCHAR) from page_region pr where pr.region_id = r.id), :pageId) as "pageId" from (select 1) one left join region r on CAST(r.id as VARCHAR) = :id'),
  -- Fields <- region form
  (-30005, -24000, -23100,
   'select ''Fields'', CAST(:regionId as VARCHAR) as "id"'),
  -- Field form <- fields
  (-30006, -24100, -24000,
   'select case when f.id is null then ''New field'' else f.name end, coalesce((select CAST(min(rf.region_id) as VARCHAR) from region_field rf where rf.field_id = f.id), :regionId) as "regionId" from (select 1) one left join field f on CAST(f.id as VARCHAR) = :id');

commit;
