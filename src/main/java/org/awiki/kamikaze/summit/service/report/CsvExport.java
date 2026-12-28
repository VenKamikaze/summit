package org.awiki.kamikaze.summit.service.report;

import java.io.Closeable;
import java.io.IOException;
import java.io.OutputStream;
import java.nio.channels.Channels;
import java.nio.channels.FileChannel;
import java.nio.file.Files;
import java.nio.file.StandardOpenOption;

/**
 * A report as a complete CSV file. It is on disk, so that a client that reads slowly keeps no database
 * connection busy. The file goes away when this is closed, or with the process.
 */
public class CsvExport implements Closeable {

  private final String reportName;
  private final FileChannel file;

  CsvExport(final String reportName) throws IOException {
    this.reportName = reportName;
    this.file = FileChannel.open(Files.createTempFile("summit-report-", ".csv"),
            StandardOpenOption.READ, StandardOpenOption.WRITE, StandardOpenOption.DELETE_ON_CLOSE);
  }

  public String getReportName() {
    return reportName;
  }

  public long getSize() throws IOException {
    return file.size();
  }

  /** Not to be closed: that would close the file. */
  OutputStream getOutputStream() {
    return Channels.newOutputStream(file);
  }

  public void writeTo(final OutputStream out) throws IOException {
    file.position(0);
    Channels.newInputStream(file).transferTo(out);
  }

  @Override
  public void close() throws IOException {
    file.close();
  }
}
