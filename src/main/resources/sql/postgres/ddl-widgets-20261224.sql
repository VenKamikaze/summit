/* DDL and template delta 2026-12-24: input items.
 *
 *  - FIELD: help text, placeholder, maximum length, and the values of a checkbox.
 *  - Field templates -65 to -74 (date, date and time, checkbox, radio group, display only,
 *    password, email, URL, decimal number), and -1068 for the options of a radio group.
 *  - Field templates -61 to -64 show the help text and the error of a failed validation.
 *  - Label template -1000 has an element id that differs from the ones of the fields.
 *
 * Replaces the source of -61 to -64 and -1000: move your own changes to them to a template
 * with an id of your own first.
 *
 * Re-runnable. ddl.sql and setup-backend.sql have the same content for fresh databases.
 */

START TRANSACTION;

alter table FIELD add column if not exists HELP_TEXT character varying(4000);
alter table FIELD add column if not exists PLACEHOLDER character varying(200);
alter table FIELD add column if not exists MAX_LENGTH integer;
alter table FIELD add column if not exists CHECKED_VALUE character varying(200);
alter table FIELD add column if not exists UNCHECKED_VALUE character varying(200);

insert into template (id, parent_id, description, class_name, source) values
(-61, null, 'Input Item - Text', 'org.awiki.kamikaze.summit.dto.render.FieldDto', '<div class="field">##__LABEL-LEFT__##<input type="text" name="##__NAME__##" id="##__ID__##" value="##__DATA__##"##__ATTRIBUTES__## />##__LABEL-RIGHT__####__FIELD-ERROR__####__HELP__##</div>'),
(-62, null, 'Input Item - Number', 'org.awiki.kamikaze.summit.dto.render.FieldDto', '<div class="field">##__LABEL-LEFT__##<input type="number" name="##__NAME__##" id="##__ID__##" value="##__DATA__##"##__ATTRIBUTES__## />##__LABEL-RIGHT__####__FIELD-ERROR__####__HELP__##</div>'),
(-63, null, 'Input Item - DropDown', 'org.awiki.kamikaze.summit.dto.render.DropDownFieldDto', '<div class="field">##__LABEL-LEFT__##<select name="##__NAME__##" id="##__ID__##"##__ATTRIBUTES__##>##__DATA__##</select>##__LABEL-RIGHT__####__FIELD-ERROR__####__HELP__##</div>'),
(-64, null, 'Input Item - TextArea', 'org.awiki.kamikaze.summit.dto.render.FieldDto', '<div class="field">##__LABEL-LEFT__##<textarea name="##__NAME__##" id="##__ID__##" rows="10" cols="80"##__ATTRIBUTES__##>##__DATA__##</textarea>##__LABEL-RIGHT__####__FIELD-ERROR__####__HELP__##</div>'),
(-65, null, 'Input Item - Date', 'org.awiki.kamikaze.summit.dto.render.FieldDto', '<div class="field">##__LABEL-LEFT__##<input type="date" name="##__NAME__##" id="##__ID__##" value="##__DATA__##"##__ATTRIBUTES__## />##__LABEL-RIGHT__####__FIELD-ERROR__####__HELP__##</div>'),
(-66, null, 'Input Item - Date and Time', 'org.awiki.kamikaze.summit.dto.render.FieldDto', '<div class="field">##__LABEL-LEFT__##<input type="datetime-local" name="##__NAME__##" id="##__ID__##" value="##__DATA__##"##__ATTRIBUTES__## />##__LABEL-RIGHT__####__FIELD-ERROR__####__HELP__##</div>'),
(-67, null, 'Input Item - Checkbox', 'org.awiki.kamikaze.summit.dto.render.FieldDto', '<div class="field">##__LABEL-LEFT__##<input type="checkbox" name="##__NAME__##" id="##__ID__##" value="##__CHECKED-VALUE__##" ##__CHECKED__####__ATTRIBUTES__## />##__LABEL-RIGHT__##<input type="hidden" name="##__NAME__##" value="##__UNCHECKED-VALUE__##" />##__FIELD-ERROR__####__HELP__##</div>'),
(-68, null, 'Input Item - Radio Group', 'org.awiki.kamikaze.summit.dto.render.DropDownFieldDto', '<div class="field">##__LABEL-LEFT__##<div class="field-options" role="radiogroup" id="##__ID__##" aria-labelledby="##__LABEL-ID__##"##__ATTRIBUTES__##>##__DATA__##</div>##__LABEL-RIGHT__##<input type="hidden" name="##__NAME__##" value="" />##__FIELD-ERROR__####__HELP__##</div>'),
(-69, null, 'Input Item - Display Only', 'org.awiki.kamikaze.summit.dto.render.FieldDto', '<div class="field">##__LABEL-LEFT__##<output class="field-display" id="##__ID__##"##__ATTRIBUTES__##>##__DATA__##</output>##__LABEL-RIGHT__####__FIELD-ERROR__####__HELP__##</div>'),
(-70, null, 'Input Item - Display Only, Submitted', 'org.awiki.kamikaze.summit.dto.render.FieldDto', '<div class="field">##__LABEL-LEFT__##<output class="field-display" id="##__ID__##"##__ATTRIBUTES__##>##__DATA__##</output><input type="hidden" name="##__NAME__##" value="##__DATA__##" />##__LABEL-RIGHT__####__FIELD-ERROR__####__HELP__##</div>'),
(-71, null, 'Input Item - Password', 'org.awiki.kamikaze.summit.dto.render.FieldDto', '<div class="field">##__LABEL-LEFT__##<input type="password" name="##__NAME__##" id="##__ID__##" autocomplete="new-password"##__ATTRIBUTES__## />##__LABEL-RIGHT__####__FIELD-ERROR__####__HELP__##</div>'),
(-72, null, 'Input Item - Email', 'org.awiki.kamikaze.summit.dto.render.FieldDto', '<div class="field">##__LABEL-LEFT__##<input type="email" name="##__NAME__##" id="##__ID__##" value="##__DATA__##"##__ATTRIBUTES__## />##__LABEL-RIGHT__####__FIELD-ERROR__####__HELP__##</div>'),
(-73, null, 'Input Item - URL', 'org.awiki.kamikaze.summit.dto.render.FieldDto', '<div class="field">##__LABEL-LEFT__##<input type="url" name="##__NAME__##" id="##__ID__##" value="##__DATA__##"##__ATTRIBUTES__## />##__LABEL-RIGHT__####__FIELD-ERROR__####__HELP__##</div>'),
(-74, null, 'Input Item - Decimal Number', 'org.awiki.kamikaze.summit.dto.render.FieldDto', '<div class="field">##__LABEL-LEFT__##<input type="number" name="##__NAME__##" id="##__ID__##" value="##__DATA__##" step="any"##__ATTRIBUTES__## />##__LABEL-RIGHT__####__FIELD-ERROR__####__HELP__##</div>'),
(-1000, null, 'Label', 'org.awiki.kamikaze.summit.dto.render.LabelDto', '<label class="##__LABEL-CLASS__##" ##__LABEL-FOR__## id="##__LABEL-ID__##">##__DATA__##</label>'),
(-1068, -68, 'Radio Group Option Item', 'org.awiki.kamikaze.summit.dto.render.DropDownOptionItemDto', '<label class="field-option"><input type="radio" name="##__FIELD-NAME__##" ##__CHECKED__## value="##__KEY__##" /> ##__DATA__##</label>')
on conflict (id) do update set parent_id = excluded.parent_id, description = excluded.description, class_name = excluded.class_name, source = excluded.source;

update code_field_type set description = 'Drop-Down or Radio Group' where code = 'DROPDOWN';

commit;
