package org.awiki.kamikaze.summit.service;

import java.util.Collection;
import java.util.List;
import java.util.Map;

import org.awiki.kamikaze.summit.dto.render.PageItem;
import org.awiki.kamikaze.summit.dto.render.PageProcessingSourceSelectDto;
import org.awiki.kamikaze.summit.service.processor.bindvars.BindVar;
import org.springframework.jdbc.core.SqlParameter;
import org.springframework.util.MultiValueMap;

public interface BindVarService
{
  /**
   * From a source statement (String query) and a set of Map<String fieldName, PageItem field>, create a List<BindVar>
   * @param query - the source statement with bind vars being referenced within (via syntax :bindVar)
   * @param Map<FieldName, Field>
   * @return List<BindVar>
   * For the source of a report, text or chart region: a blank text is null too, so that an empty filter is the same as none.
   */
  public List<BindVar> createBindVarsFromFields(final String query, final Map<String, PageItem<String>> fields);
  
  /**
   * From a source statement (String query) and a Map<String, String> urlParameters, create a List<BindVar> (each of Type varchar)
   * @param query - the source statement with bind vars being referenced within (via syntax :bindVar)
   * @param Map<String, String> parameterMap
   * @return List<BindVar> (each of Type varchar)
   */
  public List<BindVar> createVarcharBindVarsFromParameterMap(final String query, final MultiValueMap<String, String> parameterMap);
  
  /**
   * The bind variables of the source of a field, which runs before the fields have their values: they come
   * from the request parameters, else from the values that page processing selected for a field, else they are null.
   * @return List<BindVar> (each of Type varchar), one for every bind variable in the query
   */
  public List<BindVar> createBindVarsForFieldSource(final String query, final Map<String, PageProcessingSourceSelectDto> populatedFields,
          final MultiValueMap<String, String> parameterMap);
  
  /**
   * @param query - for the reserved :APP_USER, which is not a field
   * @param fields that have already been processed and have PostProcessed values.
   * @return
   */
  public List<BindVar> convertFieldsToBindVars(final String query, Collection<PageItem<String>> fields);
  
  /**
   * Before performing actual queries against a JDBC driver, we need to convert our BindVar types into
   * Spring SqlParamter types.
   * TODO: We should probably just use Spring's SqlParameterValue all the way through considering we are mostly
   * tied to spring anyway
   * @param bindVars
   * @return
   */
  public Map<String, SqlParameter> convertBindVarsToSqlParameterMap(List<BindVar> bindVars);
}
