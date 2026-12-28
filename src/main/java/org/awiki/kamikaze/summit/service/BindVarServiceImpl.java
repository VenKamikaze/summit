package org.awiki.kamikaze.summit.service;

import java.util.ArrayList;
import java.util.Collection;
import java.util.HashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import java.util.stream.Collectors;

import org.apache.commons.collections4.MapUtils;
import org.awiki.kamikaze.summit.dto.render.PageItem;
import org.awiki.kamikaze.summit.dto.render.PageProcessingSourceSelectDto;
import org.awiki.kamikaze.summit.mapper.BindVarMapper;
import org.awiki.kamikaze.summit.security.AppUser;
import org.awiki.kamikaze.summit.service.processor.bindvars.BindVar;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.jdbc.core.SqlParameter;
import org.springframework.jdbc.core.SqlParameterValue;
import org.springframework.stereotype.Service;
import org.springframework.util.MultiValueMap;

@Service
public class BindVarServiceImpl implements BindVarService
{
  private BindVarMapper mapper;
  
  /**
   * Skips over what cannot contain a bind variable (string literals, quoted identifiers,
   * comments and ::casts), so a match is only a bind variable if it has a group 1.
   */
  private static final Pattern SQL_TOKENS = Pattern.compile("'(?:[^']|'')*+'|\"[^\"]*+\"|--[^\\n]*+|/\\*.*?\\*/|::|:(\\w+)", Pattern.DOTALL);

  @Autowired
  public void setMapper(BindVarMapper mapper) {
    this.mapper = mapper;
  }

  /**
   * @return the names of the bind variables in a SQL statement, in order of first use.
   */
  static Set<String> findBindVarNames(final String sql) {
    final Set<String> names = new LinkedHashSet<>();
    final Matcher m = SQL_TOKENS.matcher(sql);
    while(m.find()) {
      if(m.group(1) != null) {
        names.add(m.group(1));
      }
    }
    return names;
  }

  /** The reserved :APP_USER, as the query spells it. Nothing in the request or page can set it. */
  private static BindVar appUserBind(final String name) {
    return new BindVar(AppUser.currentName(), java.sql.Types.VARCHAR, name);
  }

  private static List<BindVar> appUserBinds(final String sql) {
    return findBindVarNames(sql).stream().filter(AppUser::isBindName).map(BindVarServiceImpl::appUserBind).collect(Collectors.toList());
  }

  private static boolean isNotAppUser(final PageItem<String> field) {
    return !AppUser.isBindName(field.getName());
  }

  @Override
  public List<BindVar> createBindVarsFromFields(String regionQuery, final Map<String, PageItem<String>> fields) {
    Map<String, PageItem<String>> fieldsForBinding = new HashMap<String, PageItem<String>>();
    
    for(final String name : findBindVarNames(regionQuery)) {
      if (fields.containsKey(name)) {
        fieldsForBinding.put(name, fields.get(name));
      }
    }
    
    final List<BindVar> bindVars = convertFieldsToBindVars(regionQuery, fieldsForBinding.values());
    // An empty filter is the same as none, in whatever way it was emptied.
    bindVars.stream().filter(bindVar -> "".equals(bindVar.getValue())).forEach(bindVar -> bindVar.setValue(null));
    return bindVars;
  }

  @Override
  public List<BindVar> createVarcharBindVarsFromParameterMap(String regionQuery, final MultiValueMap<String, String> parameterMap) {
    final List<BindVar> bindVars = new ArrayList<>(parameterMap.size());
    
    for(final String name : findBindVarNames(regionQuery)) {
      if (AppUser.isBindName(name)) {
        bindVars.add(appUserBind(name));
      }
      else if (parameterMap.containsKey(name)) {
        bindVars.add(new BindVar(parameterMap.get(name).get(0), java.sql.Types.VARCHAR, name)); // TODO FIXME: work with multiple values!
      }
    }
    
    return bindVars;
  }

  @Override
  public List<BindVar> createBindVarsForFieldSource(final String query, final Map<String, PageProcessingSourceSelectDto> populatedFields,
          final MultiValueMap<String, String> parameterMap) {
    final List<BindVar> bindVars = new ArrayList<>();
    for(final String name : findBindVarNames(query)) {
      if(AppUser.isBindName(name)) {
        bindVars.add(appUserBind(name));
        continue;
      }
      String value = parameterMap.getFirst(name);
      if(value == null && populatedFields != null && populatedFields.containsKey(name)) {
        value = populatedFields.get(name).getFieldValue().getResultValue();
      }
      bindVars.add(new BindVar(value, java.sql.Types.VARCHAR, name));
    }
    return bindVars;
  }

  @Override
  public List<BindVar> convertFieldsToBindVars(final String query, Collection<PageItem<String>> fields) {
    final List<BindVar> bindVars = appUserBinds(query);
    bindVars.addAll(fields.parallelStream().filter(BindVarServiceImpl::isNotAppUser).map(f -> mapper.map(f)).collect(Collectors.toList()));
    return bindVars;
    //return new ArrayList<>(CollectionUtils.collect(fields, mapper));
  }
  
  /**
   * TODO: We should probably just use Spring's SqlParameterValue all the way through considering we are mostly
   * tied to spring anyway
   * @param bindVars
   * @return
   */
  @SuppressWarnings("unchecked") // for empty map
  public Map<String, SqlParameter> convertBindVarsToSqlParameterMap(List<BindVar> bindVars) {
    if(bindVars == null)
      return MapUtils.EMPTY_SORTED_MAP;
    
    final Map<String, SqlParameter> paramMap = new HashMap<>(bindVars.size()); // possibly this size or smaller.
    for (BindVar var : bindVars) {
      paramMap.put(var.getBindParameter(), new SqlParameterValue(new SqlParameter(var.getBindParameter(), var.getType()), var.getValue()) );
    }
    return paramMap;
  }
}
