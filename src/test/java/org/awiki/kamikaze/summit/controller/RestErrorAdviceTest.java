package org.awiki.kamikaze.summit.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.mockito.Mockito.mock;

import java.io.IOException;
import java.net.SocketTimeoutException;
import java.util.List;

import org.apache.catalina.connector.ClientAbortException;
import org.awiki.kamikaze.summit.exception.ErrorDescriber;
import org.awiki.kamikaze.summit.exception.ServiceBusyException;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.springframework.boot.test.system.CapturedOutput;
import org.springframework.boot.test.system.OutputCaptureExtension;
import org.springframework.mock.web.MockHttpServletRequest;
import org.springframework.mock.web.MockHttpServletResponse;

@ExtendWith(OutputCaptureExtension.class)
class RestErrorAdviceTest {

    private final RestErrorAdvice advice = new RestErrorAdvice(mock(ErrorDescriber.class));
    private final MockHttpServletRequest request = new MockHttpServletRequest("GET", "/api/filter/csv/1");
    private final MockHttpServletResponse response = new MockHttpServletResponse();

    @Test
    void aCancelledDownloadIsNoError(final CapturedOutput output) throws Exception {
        response.setCommitted(true);
        assertNull(advice.failed(new ClientAbortException(new IOException("Broken pipe")), request, response));
        assertNull(advice.failed(new ClientAbortException(new SocketTimeoutException()), request, response));
        // Not that there is no output at all: threads of the application contexts of other tests log as well.
        for(final String logged : List.of("RestErrorAdvice", "/api/filter/csv/1", "Broken pipe", "SocketTimeoutException")) {
            assertFalse(output.getAll().contains(logged), output.getAll());
        }
    }

    @Test
    void anotherFailureHalfwayBreaksTheResponseOff(final CapturedOutput output) {
        response.setCommitted(true);
        final IOException failure = new IOException("disk");
        assertSame(failure, assertThrows(IOException.class, () -> advice.failed(failure, request, response)));
        assertEquals(true, output.getAll().contains("Failed: GET /api/filter/csv/1"));
    }

    @Test
    void tooManyExportsAreUnavailable() {
        assertEquals(503, advice.busy(new ServiceBusyException("wait")).getStatusCode().value());
    }
}
