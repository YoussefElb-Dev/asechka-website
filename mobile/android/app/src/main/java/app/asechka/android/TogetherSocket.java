package app.asechka.android;

import java.io.*;
import java.net.*;
import java.nio.charset.StandardCharsets;
import java.util.*;
import javax.net.ssl.*;

/** Lightweight TLS WebSocket listener for /api/together live sync events (<100ms partner updates). */
final class TogetherSocket {
  interface Listener {
    void onConnected(boolean live);
    void onSync();
  }

  private final ApiClient api;
  private final Listener listener;
  private volatile boolean active;
  private volatile Socket socket;
  private volatile OutputStream output;
  private Thread loop;

  TogetherSocket(ApiClient api, Listener listener) {
    this.api = api;
    this.listener = listener;
  }

  synchronized void setActive(boolean next) {
    if (active == next) return;
    active = next;
    closeSocket();
    if (loop != null) {
      loop.interrupt();
      loop = null;
    }
    if (!active) {
      listener.onConnected(false);
      return;
    }
    loop = new Thread(this::runLoop, "asechka-live-sync");
    loop.setDaemon(true);
    loop.start();
  }

  synchronized void close() {
    setActive(false);
  }

  private void closeSocket() {
    Socket s = socket;
    socket = null;
    output = null;
    if (s != null) {
      try { s.close(); } catch (Exception ignored) {}
    }
  }

  private void runLoop() {
    long backoff = 2000L;
    while (active && !Thread.currentThread().isInterrupted()) {
      if (!api.connected() || !api.signedIn()) {
        listener.onConnected(false);
        sleepQuiet(3000L);
        continue;
      }
      String cookie = api.sessionCookie();
      if (cookie.isEmpty()) {
        listener.onConnected(false);
        sleepQuiet(3000L);
        continue;
      }
      try {
        connectAndRead(cookie);
        backoff = 2000L;
      } catch (Exception ignored) {
      } finally {
        closeSocket();
        listener.onConnected(false);
      }
      if (!active) break;
      sleepQuiet(backoff);
      backoff = Math.min(backoff * 2L, 10000L);
    }
  }

  private void connectAndRead(String cookie) throws Exception {
    String base = api.baseUrl();
    String wsUrl = base.replaceFirst("^https://", "wss://").replaceFirst("^http://", "ws://") + "/api/together";
    URI uri = new URI(wsUrl);
    if (!"wss".equalsIgnoreCase(uri.getScheme()) || uri.getHost() == null) return;
    int port = uri.getPort() < 0 ? 443 : uri.getPort();
    Socket tcp = new Socket();
    socket = tcp;
    if (!active) { tcp.close(); return; }
    tcp.connect(new InetSocketAddress(uri.getHost(), port), 12000);
    SSLSocket tls = (SSLSocket) ((SSLSocketFactory) SSLSocketFactory.getDefault())
        .createSocket(tcp, uri.getHost(), port, true);
    socket = tls;
    if (!active) { tls.close(); return; }
    SSLParameters params = tls.getSSLParameters();
    boolean endpointChecked = false;
    try {
      SSLParameters.class.getMethod("setEndpointIdentificationAlgorithm", String.class)
          .invoke(params, "HTTPS");
      tls.setSSLParameters(params);
      endpointChecked = true;
    } catch (NoSuchMethodException ignored) {}
    tls.setSoTimeout(65000);
    tls.startHandshake();
    if (!endpointChecked && !HttpsURLConnection.getDefaultHostnameVerifier().verify(uri.getHost(), tls.getSession())) {
      throw new SSLHandshakeException("Certificate mismatch");
    }
    String key = GamesWire.nonce();
    String host = uri.getHost() + (port == 443 ? "" : ":" + port);
    OutputStream out = new BufferedOutputStream(tls.getOutputStream());
    String req = "GET /api/together HTTP/1.1\r\n"
        + "Host: " + host + "\r\n"
        + "Origin: " + base + "\r\n"
        + "Cookie: " + cookie + "\r\n"
        + "User-Agent: " + api.userAgent() + "\r\n"
        + "Upgrade: websocket\r\n"
        + "Connection: Upgrade\r\n"
        + "Sec-WebSocket-Version: 13\r\n"
        + "Sec-WebSocket-Key: " + key + "\r\n\r\n";
    out.write(req.getBytes(StandardCharsets.US_ASCII));
    out.flush();
    String[] lines = GamesWire.header(tls.getInputStream()).split("\r\n");
    if (lines.length == 0 || !lines[0].matches("HTTP/1\\.[01] 101(?: .*|)")) {
      throw new IOException("Live sync upgrade declined");
    }
    Map<String, String> headers = new HashMap<>();
    for (int i = 1; i < lines.length; i++) {
      int colon = lines[i].indexOf(':');
      if (colon > 0) headers.put(lines[i].substring(0, colon).toLowerCase(Locale.US), lines[i].substring(colon + 1).trim());
    }
    if (!GamesWire.accept(key).equals(headers.get("sec-websocket-accept"))) {
      throw new IOException("Invalid WebSocket accept");
    }
    output = out;
    listener.onConnected(true);
    InputStream in = new BufferedInputStream(tls.getInputStream());
    ByteArrayOutputStream fragments = null;
    while (active) {
      GamesWire.Frame frame;
      try {
        frame = GamesWire.read(in);
      } catch (SocketTimeoutException timeout) {
        sendFrame(9, new byte[0]);
        continue;
      }
      if (frame.opcode == 8) {
        sendFrame(8, frame.bytes);
        return;
      }
      if (frame.opcode == 9) {
        sendFrame(10, frame.bytes);
        continue;
      }
      if (frame.opcode == 10) continue;
      if (frame.opcode == 1) {
        if (fragments != null) return;
        if (frame.fin) {
          handleMessage(GamesWire.utf8(frame.bytes));
          continue;
        }
        fragments = new ByteArrayOutputStream();
      } else if (fragments == null) {
        return;
      }
      if (fragments.size() + frame.bytes.length > GamesWire.LIMIT) return;
      fragments.write(frame.bytes);
      if (frame.fin) {
        handleMessage(GamesWire.utf8(fragments.toByteArray()));
        fragments = null;
      }
    }
  }

  private void handleMessage(String text) {
    if (text != null && text.contains("\"sync\"")) {
      listener.onSync();
    }
  }

  private synchronized void sendFrame(int opcode, byte[] bytes) {
    OutputStream out = output;
    if (out == null) return;
    try {
      GamesWire.write(out, opcode, bytes);
    } catch (Exception ignored) {}
  }

  private static void sleepQuiet(long ms) {
    try {
      Thread.sleep(ms);
    } catch (InterruptedException ignored) {
      Thread.currentThread().interrupt();
    }
  }
}
