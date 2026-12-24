/* Template delta for databases created before the CSRF and report region changes.
 * setup-backend.sql has the same content for fresh databases.
 *
 *  -103       form region: submit the CSRF token. Without it every form POST is
 *             rejected with a 403.
 *  -200/-102  report regions: render the region's fields in their own div. The report
 *             JS replaces the contents of mustacheReportRegion-<id>, which removed them.
 *
 * Re-runnable.
 */

update template
set source = replace(source,
  '<input type="hidden" id="form-##__REGION-ID__##" name="__SUMMIT_FORM_ID__"',
  '<input type="hidden" name="_csrf" value="##__CSRF__##" /><input type="hidden" id="form-##__REGION-ID__##" name="__SUMMIT_FORM_ID__"')
where id = -103 and source not like '%##__CSRF__##%';

update template
set source = replace(source,
  '<div class="regionContent" id="mustacheReportRegion-##__REGION-ID__##">##__DATA__##</div>',
  '<div class="regionContent" id="regionFields-##__REGION-ID__##">##__DATA__##</div> <div class="regionContent" id="mustacheReportRegion-##__REGION-ID__##"></div>')
where id in (-200, -102) and source not like '%regionFields-%';
