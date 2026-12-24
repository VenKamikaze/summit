/* Template delta for databases created before 2026-12-24.
 * setup-backend.sql has the same content for fresh databases.
 *
 *  -90  new: help text between the fields of a form. Shows the source of the field, has no input.
 *  -84  new: submit button for a less common action, styled as a secondary button.
 *
 * Load this file before the summitdev files, which use both. Re-runnable.
 */

START TRANSACTION;

insert into template (id, parent_id, description, class_name, source) values
(-90, null, 'Help text (no input)', 'org.awiki.kamikaze.summit.dto.render.FieldDto', '<div class="field field-help" id="##__ID__##">##__DATA__##</div>'),
(-84, null, 'Input Item - Submit, secondary', 'org.awiki.kamikaze.summit.dto.render.FieldDto', '<div class="field field-button"><input type="submit" class="summit-button-secondary" name="##__NAME__##" id="##__ID__##" value="##__NAME__##" /></div>')
on conflict (id) do update set description = excluded.description, class_name = excluded.class_name, source = excluded.source;

commit;
