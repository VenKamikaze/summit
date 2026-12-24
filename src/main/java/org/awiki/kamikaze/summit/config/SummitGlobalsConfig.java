package org.awiki.kamikaze.summit.config;

import java.util.Map;

import org.awiki.kamikaze.summit.security.IdeAccess;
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
  private String homePath = IdeAccess.IDE_HOME;

  /**
   * Whether error pages and messages show the cause, the metadata at fault and its SQL. If it is not set, those
   * who may use the IDE get to see them: everyone with summit.ide.access=open, otherwise logged-in developers.
   */
  private Boolean showErrorDetails;

  /** Whether those who may use the IDE get a bar with links to it on the pages of applications. */
  private boolean devToolbar = true;
}
