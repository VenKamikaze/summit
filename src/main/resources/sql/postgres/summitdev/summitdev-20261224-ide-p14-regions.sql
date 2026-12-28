/* Summit IDE (application -20000): what the region form (p5) says about each region type.
 *
 * Only a function, re-runnable. The rows that show it are in summitdev-20260702-ide-p5-regions.sql
 * with ids -34000..-34099; js/summit-ide-region.js shows the inputs that belong to the chosen type.
 */

START TRANSACTION;

-- For each region type (a chart also per chart type): its help texts, and an example that works as it is.
create or replace function summit_ide_region_types() returns text
language sql immutable as $fn$
  select jsonb_build_object(
    'Report', jsonb_build_object(
      'help', 'A report shows the rows of a query as a table, with search, sorting, pages and a download.',
      'example', $x$-- One line per row. The aliases are the headings; _id is the key for links, and not shown.
-- To see your own data, use a table instead of the values, for example:
--   select id as _id, name as "Name", city as "City" from customer order by name, id
select id as _id, name as "Name", city as "City"
  from (values (1, 'Anna', 'Bern'), (2, 'Ben', 'Chur')) as customer (id, name, city)
 order by name, id$x$),
    'Form', jsonb_build_object(
      'help', 'A form holds fields and buttons. It has no query of its own: a processing of the page loads the values and saves them. After saving, add fields with the button Fields.'),
    'Text', jsonb_build_object(
      'help', 'A text region shows what you write: a heading, instructions, or the details of a row.',
      'source_help', 'Optional: a query, of which the first row fills the {{column}}s of the text. If it finds no row, they stay blank. Write :shopId for the value of a (hidden) field shopId of this region; add that field after saving.',
      'content', $x$<p>Hello {{name}}, you have <strong>{{open_orders}}</strong> open orders.</p>$x$,
      'example', $x$-- One row. {{name}} in the text is the column name, {{open_orders}} the column open_orders.
-- To see your own data, use a table instead of the values, for example:
--   select name, city from customer where id = :id
select name, open_orders
  from (values ('Anna', 3)) as customer (name, open_orders)$x$),
    'Chart bar', jsonb_build_object(
      'help', 'Bars compare amounts, such as orders per status. They are drawn from top to bottom in the order of the query.',
      'source_help', 'First column: the name next to each bar. Every other column must be a number, and is drawn as a bar with its alias as the name; at most 8. Up to 100 rows.',
      'example', $x$-- First column: the name of each bar. Then one or more numbers.
-- To see your own data, use a table instead of the values, for example:
--   select status as "Status", count(*) as "Orders" from customer_order group by status order by 2 desc
select status as "Status", orders as "Orders"
  from (values ('Open', 12), ('Sent', 31), ('Returned', 4)) as t (status, orders)
 order by 2 desc$x$),
    'Chart line', jsonb_build_object(
      'help', 'Lines show how something develops, such as orders per month. The points stand from left to right in the order of the query.',
      'source_help', 'First column: the label below, usually a date. Every other column must be a number, and is drawn as a line with its alias as the name; at most 8. Up to 1000 rows. The points have equal distances, so a month without data needs a row too; a number that is null leaves a gap.',
      'example', $x$-- First column: the date below. Then one or more numbers, each a line.
-- To see your own data, use a table instead of the values, for example:
--   select date_trunc('month', ordered_at) as "Month", count(*) as "Orders" from customer_order group by 1 order by 1
select month as "Month", orders as "Orders"
  from (values (date '2026-01-01', 12), (date '2026-02-01', 19), (date '2026-03-01', 17), (date '2026-04-01', 24)) as t (month, orders)
 order by 1$x$),
    'Chart number', jsonb_build_object(
      'help', 'Single numbers show the most important figures in large type, such as open orders and revenue.',
      'source_help', 'One row. Each column is a figure, with its alias as the name.',
      'example', $x$-- One row. Each column is a figure.
-- To see your own data, use a table instead of the values, for example:
--   select count(*) as "Orders", sum(amount) as "Revenue" from customer_order
select count(*) as "Orders", sum(amount) as "Revenue"
  from (values (120.50), (99.00), (1250.00)) as customer_order (amount)$x$)
  )::text
$fn$;

commit;
