/* DDL and template delta 2026-12-24: text and chart regions, and regions next to each other.
 *
 *  - REGION.CONTENT and REGION.CHART_TYPE, PAGE_REGION.WIDTH, and the region types Text and Chart.
 *  - Region templates -120 (text) and -121 (chart), and -122 for the region form of the IDE.
 *
 * Re-runnable. ddl.sql, setup-codetables.sql and setup-backend.sql have the same content for fresh databases.
 */

START TRANSACTION;

alter table REGION add column if not exists CONTENT text;
alter table REGION add column if not exists CHART_TYPE character varying(10) check (CHART_TYPE in ('bar', 'line', 'number'));
alter table PAGE_REGION add column if not exists WIDTH character varying(10) check (WIDTH in ('full', 'half', 'third', 'twothirds'));

insert into CODE_REGION_TYPE values
  ('Text', 'Text Region', 3, 'dml_selrow'),
  ('Chart', 'Chart Region', 4, 'dml_select')
on conflict (code) do nothing;

insert into template (id, parent_id, description, class_name, source) values
(-120, null, 'Summit Text Region', 'org.awiki.kamikaze.summit.dto.render.RegionDto', '<link type="text/css" rel="stylesheet" media="all" href="##__CONTEXTPATH__##/styles/regions.css" /> <div class="region" id="textRegion-##__REGION-ID__##"><h2 class="region-title">##__REGION-NAME__##</h2>##__DATA__##</div>'),
(-121, null, 'Summit Chart Region', 'org.awiki.kamikaze.summit.dto.render.RegionDto', '<link type="text/css" rel="stylesheet" media="all" href="##__CONTEXTPATH__##/styles/regions.css" /> <script type="text/javascript" src="##__CONTEXTPATH__##/js/summit-chart.js"></script> <div class="region" id="chartRegion-##__REGION-ID__##"><h2 class="region-title">##__REGION-NAME__##</h2>##__DATA__##</div> <script type="text/javascript"> Summit.Chart.initialiseRegion("##__REGION-ID__##"); </script>'),
(-122, null, 'IDE - Behaviour of the region form', 'org.awiki.kamikaze.summit.dto.render.FieldDto (IDE only)', '<div id="summit-ide-region-types" hidden>##__DATA__##</div> <script type="text/javascript" src="##__CONTEXTPATH__##/js/summit-ide-region.js"></script>')
on conflict (id) do update set description = excluded.description, class_name = excluded.class_name, source = excluded.source;

commit;
