/* Template delta for databases created before 2026-12-24.
 * setup-backend.sql has the same content for fresh databases.
 *
 *  -64  textarea: browsers ignore one line break directly after the opening tag,
 *       so the template has one of its own. Without it, a value that starts with a
 *       line break loses it each time its form is saved.
 *
 * Re-runnable.
 */

update template set source = '<div class="field">##__LABEL-LEFT__##<textarea name="##__NAME__##" id="##__ID__##" rows="10" cols="80">
##__DATA__##</textarea>##__LABEL-RIGHT__##</div>'
where id = -64;
