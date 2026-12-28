package org.awiki.kamikaze.summit.exception;

/**
 * Records which piece of page metadata (region, field, processing, ...) was being
 * handled when something failed, so that the error can be shown to the developer of
 * the page. Nests: a region's exception can wrap the one of the field at fault.
 */
public class PageItemException extends RuntimeException
{
  private static final long serialVersionUID = 3871255298874419923L;

  private final String itemType;
  private final transient Object itemId;
  private final String location;
  private final String source;

  /**
   * @param itemType what kind of metadata row it is, e.g. "region"
   * @param id       its ID
   * @param name     its name or other description
   * @param source   the authored source that failed, null if unknown
   */
  public PageItemException(final String itemType, final Object id, final String name, final String source, final Throwable cause) {
    super(itemType + " '" + name + "' (id " + id + ")", cause);
    this.itemType = itemType;
    this.itemId = id;
    this.location = getMessage();
    this.source = source;
  }

  public String getItemType() {
    return itemType;
  }

  public Object getItemId() {
    return itemId;
  }

  public String getLocation() {
    return location;
  }

  public String getSource() {
    return source;
  }
}
