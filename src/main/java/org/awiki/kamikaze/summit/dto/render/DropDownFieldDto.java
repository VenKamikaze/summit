package org.awiki.kamikaze.summit.dto.render;

import java.util.ArrayList;
import java.util.List;

import org.apache.commons.lang3.StringUtils;


public class DropDownFieldDto extends FieldDto {
  
  private List<PageItem<String>> options = new ArrayList<>();
  
  public void setOptions(List<DropDownOptionItemDto> options)
  {
    this.options.clear();
    this.options.addAll(options);
  }
  
  /**
   * Selects the option with this key and deselects any other, so the last call wins.
   */
  public void setKeyAsSelected(String key) {
    for(PageItem<String> item : options) {
      DropDownOptionItemDto optionItem = ((DropDownOptionItemDto) item);
      optionItem.setSelected(key != null && key.equals(optionItem.getKey()));
    }
  }
  
  /**
   * Adds an option for a value that is not in the list. A blank one goes first.
   */
  public void addOption(DropDownOptionItemDto option) {
    options.add(StringUtils.isEmpty(option.getKey()) ? 0 : options.size(), option);
  }

  public boolean containsKey(String key) {
    for(PageItem<String> item : options) {
      if(key.equals( ((DropDownOptionItemDto) item).getKey() ) ) {
        return true;
      }
    }
    return false;
  }
  
  @Override
  public boolean hasChildPageItems()
  {
    return options != null && options.size() > 0;
  }
  
  @Override
  public List<PageItem<String>> getChildPageItems()
  {
    return options;
  }

  @Override
  public String getProcessedSource()
  {
    // TODO Auto-generated method stub
    return null;
  }
}
