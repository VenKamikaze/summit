package org.awiki.kamikaze.summit.util;

import java.net.URLDecoder;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.List;
import java.util.Set;

import org.apache.commons.lang3.StringEscapeUtils;

import org.springframework.util.LinkedMultiValueMap;
import org.springframework.util.MultiValueMap;

public class StringUtils
{
  public static final String PAGE_PARAM_KEYVALUE_SEPARATOR = ":";
  public static final String PAGE_PARAM_ITEM_SEPARATOR = ",";
  
  /**
   * Given a StringBuilder builder, find string 'target' and replace it with 'replacement'.
   * Replaces all instances.
   * @param target
   * @param replacement
   * @param builder
   * @see http://stackoverflow.com/questions/4965513/stringbuilder-vs-string-considering-replace
   */
  public static void replace( String target, String replacement, StringBuilder builder ) 
  { 
    int indexOfTarget = -1;
    while( ( indexOfTarget = builder.indexOf( target ) ) >= 0 ) { 
      builder.replace( indexOfTarget, indexOfTarget + target.length() , replacement );
    }
  }
  
  /**
   * Make a data value safe to insert into an HTML template (attribute value or
   * element text): escapes markup, and hides the ##__VAR__## marker so that data
   * which happens to contain a replacement variable (e.g. a source being edited in
   * the IDE) is shown as is, not substituted. The browser decodes both back to the
   * original text, so the value round-trips through a form unchanged.
   */
  public static String escapeDataForTemplate(final String value)
  {
    return value == null ? null : StringEscapeUtils.escapeHtml4(value).replace("##__", "&#35;&#35;__");
  }

  /** The name of a page or application to show; one without a name is e.g. "Page 12". */
  public static String nameOrId(final String name, final String type, final long id)
  {
    return org.apache.commons.lang3.StringUtils.isBlank(name) ? type + " " + id : name;
  }

  /**
   * Parse the pageParams format, key:value,key2:value2. A value may be empty or
   * contain further colons; items without a key are ignored.
   */
  public static MultiValueMap<String, String> toParameterMap(final String pageParams)
  {
    if(pageParams == null || pageParams.indexOf(PAGE_PARAM_KEYVALUE_SEPARATOR) < 1)
      return new LinkedMultiValueMap<String, String>(0);
    
    // was
    /*
    final String varsAndValues[] = pageParams.split(PAGE_PARAM_KEYVALUE_SEPARATOR);
    final String vars[] = varsAndValues[0].split(PAGE_PARAM_ITEM_SEPARATOR);
    final String values[] = varsAndValues[1].split(PAGE_PARAM_ITEM_SEPARATOR);
    
    MultiValueMap<String, String> paramMap = new LinkedMultiValueMap<>(vars.length);
    
    for(int i = 0; i < vars.length; i++) {
      paramMap.put(vars[i], Arrays.asList(values[i])); // TODO handle multiple values in pageParams
    }*/

    final String varsAndValues[] = pageParams.split(PAGE_PARAM_ITEM_SEPARATOR);
    MultiValueMap<String, String> paramMap = new LinkedMultiValueMap<>(varsAndValues.length);
    for(int i = 0; i < varsAndValues.length; i++) {
      final String[] kvp = varsAndValues[i].split(PAGE_PARAM_KEYVALUE_SEPARATOR, 2);
      if(kvp.length == 2 && !kvp[0].isEmpty()) {
        paramMap.set(kvp[0], kvp[1]); // TODO handle multiple values in pageParams
      }
    }
    
    return paramMap;
  }

  /**
   * As toParameterMap(pageParams), plus the plain request parameters other than the
   * reserved ones. pageParams wins if a parameter is given both ways.
   */
  public static MultiValueMap<String, String> toParameterMap(final String pageParams,
          final MultiValueMap<String, String> requestParams, final Set<String> reserved)
  {
    final MultiValueMap<String, String> paramMap = toParameterMap(pageParams);
    requestParams.forEach((key, values) -> {
      if(!reserved.contains(key)) {
        paramMap.putIfAbsent(key, values);
      }
    });
    return paramMap;
  }

  /**
   * The parameters submitted in a POST body. Servlet request parameters are the query
   * string's values followed by the body's, and forms post to the current URL, so
   * without this a value left in the URL by an earlier request shadows what the user
   * just submitted.
   */
  public static MultiValueMap<String, String> withoutQueryParameters(final MultiValueMap<String, String> requestParams, final String queryString)
  {
    final MultiValueMap<String, String> bodyParams = new LinkedMultiValueMap<>(requestParams.size());
    requestParams.forEach((key, values) -> bodyParams.put(key, new ArrayList<>(values)));
    if(queryString != null) {
      for(final String param : queryString.split("&")) {
        final String key;
        try {
          key = URLDecoder.decode(param.split("=", 2)[0], StandardCharsets.UTF_8);
        }
        catch(IllegalArgumentException e) {
          continue; // malformed, so the servlet container dropped it as well
        }
        final List<String> values = bodyParams.get(key);
        if(values != null) {
          values.remove(0);
          if(values.isEmpty()) {
            bodyParams.remove(key);
          }
        }
      }
    }
    return bodyParams;
  }

  /**
   * Browsers submit every line break as CRLF, whatever the text contained when it was
   * shown. Undo that (in place), so that text which was not edited compares equal to
   * what is stored, and its length is what the user sees.
   */
  public static MultiValueMap<String, String> normaliseLineBreaks(final MultiValueMap<String, String> params)
  {
    params.values().forEach(values -> values.replaceAll(
            value -> value == null ? null : value.replace("\r\n", "\n").replace('\r', '\n')));
    return params;
  }
}
