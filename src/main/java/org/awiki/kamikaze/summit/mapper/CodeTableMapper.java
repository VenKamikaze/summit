package org.awiki.kamikaze.summit.mapper;

import org.awiki.kamikaze.summit.domain.codetable.CodeTable;
import org.mapstruct.InjectionStrategy;
import org.mapstruct.Mapper;


@Mapper(componentModel = "spring", injectionStrategy = InjectionStrategy.SETTER)
public interface CodeTableMapper 
{
  default String mapToString(final CodeTable ct) {
    return ct == null ? null : ct.getCode();
  }
}
