/* Template delta for databases created before 2026-12-24.
 * setup-backend.sql has the same content for fresh databases.
 *
 *  -1000  labels: the element id is label-<id>. It was the id alone, which could be that of
 *         a field too (both number from 1), and then getElementById found the label.
 *
 * Re-runnable.
 */

update template set source = replace(source, ' id="##__ID__##"', ' id="label-##__ID__##"') where id = -1000;
