package org.awiki.kamikaze.summit.mapper;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

import org.awiki.kamikaze.summit.domain.Page;
import org.awiki.kamikaze.summit.dto.render.PageDto;
import org.awiki.kamikaze.summit.dto.render.RegionDto;
import org.awiki.kamikaze.summit.repository.ApplicationPageRepository;
import org.awiki.kamikaze.summit.util.component.CycleAvoidingMappingContext;
import org.hibernate.SessionFactory;
import org.hibernate.stat.Statistics;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.transaction.annotation.Transactional;

import jakarta.persistence.EntityManagerFactory;

/** Uses the IDE's own application form. */
@SpringBootTest(properties = "spring.jpa.properties.hibernate.generate_statistics=true")
@Transactional
class PageMapperTest {

    @Autowired
    private PageMapper mapper;
    @Autowired
    private ApplicationPageRepository applicationPages;
    @Autowired
    private EntityManagerFactory entityManagerFactory;

    @Test
    void mapsThePageWithoutLoadingItsSiblings() {
        Statistics statistics = entityManagerFactory.unwrap(SessionFactory.class).getStatistics();
        statistics.clear();

        PageDto page = mapper.map(applicationPages.findByApplicationIdAndPageId(-20000L, -21100L).getPage(), new CycleAvoidingMappingContext());

        assertEquals(1, page.getPageRegions().size());
        RegionDto region = page.getPageRegions().iterator().next().getRegionDto();
        assertFalse(region.getRegionFields().isEmpty());
        assertFalse(page.getPagePostProcessings().isEmpty());
        assertFalse(page.getValidations().isEmpty());
        assertTrue(page.getApplicationPages().isEmpty());
        assertEquals(1, statistics.getEntityStatistics(Page.class.getName()).getLoadCount());
    }
}
