package org.awiki.kamikaze.summit.config;

import java.util.Map;

import org.springframework.boot.context.properties.ConfigurationProperties;

import lombok.Data;
import lombok.Getter;
import lombok.Setter;
import lombok.ToString;

@ConfigurationProperties("summit")
@Data
@Getter
@Setter
@ToString
public class SummitGlobalsConfig 
{
  private Map<String, String> globals;

  /** Where GET / goes. Context-relative; defaults to the IDE's applications list. */
  private String homePath = "/run/-20000/-21000";

  /** Whether error pages and messages show the cause, the metadata at fault and its SQL. Turn off for end users. */
  private boolean showErrorDetails = true;
}
