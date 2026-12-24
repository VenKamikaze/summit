/* Template delta for databases created before 2026-12-24.
 * setup-backend.sql has the same content for fresh databases.
 *
 *  -64  textarea: browsers ignore one line break directly after the opening tag,
 *       so the template has one of its own. Without it, a value that starts with a
 *       line break loses it each time its form is saved.
 *
 * Re-runnable.
 */

update template set source = replace(source, '>##__DATA__##</textarea>', E'>\n##__DATA__##</textarea>')
where id = -64;
