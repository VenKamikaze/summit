package org.awiki.kamikaze.summit.controller;

import org.awiki.kamikaze.summit.config.SummitGlobalsConfig;
import org.springframework.stereotype.Controller;
import org.springframework.web.bind.annotation.GetMapping;

/**
 * Sends the bare site address to the start page, summit.home-path.
 */
@Controller
public class HomeController {

  private final SummitGlobalsConfig config;

  public HomeController(final SummitGlobalsConfig config) {
    this.config = config;
  }

  @GetMapping("/")
  public String home() {
    return "redirect:" + config.getHomePath();
  }
}
