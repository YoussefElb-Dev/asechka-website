package app.asechka.android;

import android.content.Context;
import android.content.SharedPreferences;
import android.net.ConnectivityManager;
import android.net.NetworkCapabilities;
import android.security.keystore.KeyGenParameterSpec;
import android.security.keystore.KeyProperties;
import android.util.Base64;
import java.io.*;
import java.net.*;
import java.nio.charset.StandardCharsets;
import java.security.KeyStore;
import java.util.*;
import java.util.concurrent.*;
import javax.crypto.Cipher;
import javax.crypto.KeyGenerator;
import javax.crypto.SecretKey;
import javax.crypto.spec.GCMParameterSpec;
import org.json.JSONArray;
import org.json.JSONObject;

/** Native HTTPS API with encrypted persistent snapshots and an ordered durable outbox. */
public final class ApiClient {
  public static final String SITE = "https://asechka-website.youssef-elboraei-2010.workers.dev";
  private static final String KEY = "asechka-session-v1";
  private final SharedPreferences prefs;
  private final String base;
  final OfflineStore store;
  private final Context context;
  private Boolean onlineOverride;
  private static final Set<String> syncing = new HashSet<>();
  private static final Map<String, Long> retryAt = new HashMap<>();

  void retryNow() {
    synchronized (syncing) {
      retryAt.remove(base);
    }
  }

  private String cookie = "";
  private long expires;
  private String cachedUserAgent;
  private final Map<String, String> etags = new ConcurrentHashMap<>();
  private final Set<String> verifiedMedia = Collections.newSetFromMap(new ConcurrentHashMap<>());

  synchronized String sessionCookie() {
    return cookie == null ? "" : cookie;
  }

  String baseUrl() {
    return base;
  }

  String userAgent() {
    if (cachedUserAgent != null) return cachedUserAgent;
    String version = "3.3.1";
    try {
      String name = context.getPackageManager().getPackageInfo(context.getPackageName(), 0).versionName;
      if (name != null && !name.isEmpty()) version = name;
    } catch (Exception ignored) {}
    cachedUserAgent = "Asechka-Android/" + version;
    return cachedUserAgent;
  }

  public static final class ApiError extends IOException {
    public final int status;

    ApiError(String message, int status) {
      super(message);
      this.status = status;
    }
  }

  public ApiClient(Context context) {
    this(context, (context.getApplicationInfo().flags & android.content.pm.ApplicationInfo.FLAG_DEBUGGABLE) != 0
        ? "http://127.0.0.1:4777" : SITE);
  }

  ApiClient(Context context, String base) {
    this.base = base;
    this.context = context.getApplicationContext();
    store = new OfflineStore(context, base);
    prefs =
        context.getSharedPreferences(
            base.equals(SITE) ? "private-session" : "session-" + OfflineStore.hash(base),
            Context.MODE_PRIVATE);
    try {
      String stored = prefs.getString("session", "");
      if (!stored.isEmpty()) {
        String[] parts = stored.split(":");
        Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");
        cipher.init(
            Cipher.DECRYPT_MODE,
            key(),
            new GCMParameterSpec(128, Base64.decode(parts[0], Base64.NO_WRAP)));
        cookie =
            new String(
                cipher.doFinal(Base64.decode(parts[1], Base64.NO_WRAP)), StandardCharsets.UTF_8);
        expires = prefs.getLong("expires", 0);
      }
    } catch (Exception ignored) {
      clearSession();
    }
  }

  private SecretKey key() throws Exception {
    KeyStore store = KeyStore.getInstance("AndroidKeyStore");
    store.load(null);
    if (store.containsAlias(KEY)) return (SecretKey) store.getKey(KEY, null);
    KeyGenerator generator =
        KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore");
    generator.init(
        new KeyGenParameterSpec.Builder(
                KEY, KeyProperties.PURPOSE_ENCRYPT | KeyProperties.PURPOSE_DECRYPT)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .build());
    return generator.generateKey();
  }

  public synchronized boolean signedIn() {
    return !cookie.isEmpty()
        && expires > System.currentTimeMillis()
        && prefs.getLong("expires", 0) > System.currentTimeMillis();
  }

  public synchronized void clearSession() {
    cookie = "";
    expires = 0;
    etags.clear();
    prefs.edit().clear().apply();
  }

  private synchronized void captureCookies(HttpURLConnection connection) throws IOException {
    for (Map.Entry<String, List<String>> entry : connection.getHeaderFields().entrySet()) {
      if (!"Set-Cookie".equalsIgnoreCase(entry.getKey())) continue;
      for (String value : entry.getValue())
        for (HttpCookie found : HttpCookie.parse(value)) {
          if (!"asechka_session".equals(found.getName())) continue;
          if (found.getValue().isEmpty() || found.getMaxAge() == 0) {
            clearSession();
            continue;
          }
          cookie = found.getName() + "=" + found.getValue();
          expires =
              System.currentTimeMillis() + Math.min(604800, Math.max(0, found.getMaxAge())) * 1000L;
          try {
            Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");
            cipher.init(Cipher.ENCRYPT_MODE, key());
            String stored =
                Base64.encodeToString(cipher.getIV(), Base64.NO_WRAP)
                    + ":"
                    + Base64.encodeToString(
                        cipher.doFinal(cookie.getBytes(StandardCharsets.UTF_8)), Base64.NO_WRAP);
            prefs.edit().putString("session", stored).putLong("expires", expires).commit();
          } catch (Exception error) {
            clearSession();
            throw new IOException(
                "Your phone couldn’t securely save the sign-in. Please try again.");
          }
        }
    }
  }

  public JSONObject login(String password) throws Exception {
    if (!connected()) {
      if (store.unlockWithCode(password)) return OfflineStore.json("offline", true);
      throw new ApiError(
          "Connect to unlock for the first time, or use the code last used on this phone.", 0);
    }
    JSONObject result;
    try {
      result =
          json(
              "/api/session",
              "POST",
              "password=" + URLEncoder.encode(password, "UTF-8"),
              "application/x-www-form-urlencoded");
    } catch (IOException error) {
      if (!(error instanceof ApiError)
          || ((ApiError) error).status == 0
          || ((ApiError) error).status >= 500) {
        if (store.unlockWithCode(password)) return OfflineStore.json("offline", true);
      }
      throw error;
    }
    store.rememberCode(password);
    return result;
  }

  public void logout() throws Exception {
    try {
      exchange("/api/logout", "POST", "", "application/x-www-form-urlencoded", 10000);
    } finally {
      clearSession();
      store.lock();
    }
  }

  public JSONObject get(String path) throws Exception {
    Exception failure = null;
    if (connected() && signedIn()) {
      try {
        String reqPath = path.equals("/memories.json") ? "/api/memories" : path;
        if (reqPath.equals("/api/together")) {
          String who = context.getSharedPreferences("preferences", Context.MODE_PRIVATE).getString("person", "");
          if (!who.isEmpty()) reqPath = "/api/together?actor=" + who;
        }
        JSONObject result = json(reqPath, "GET", null, null);
        if (!signedIn()) throw new ApiError("Open our little door again to sync.", 401);
        store.snapshot(path, result);
        // Login explicitly unlocks offline storage. A late GET must never undo a user lock.
        return cached(path, false);
      } catch (Exception error) {
        failure = error;
      }
    }
    JSONObject saved = store.unlocked() ? cached(path, true) : null;
    if (saved != null) return saved;
    if (failure != null) throw failure;
    throw new ApiError("Connect once to save this content on your phone.", 0);
  }

  public JSONObject getTogetherIfChanged() throws Exception {
    if (!connected() || !signedIn()) return null;
    String who = context.getSharedPreferences("preferences", Context.MODE_PRIVATE).getString("person", "");
    String reqPath = who.isEmpty() ? "/api/together" : "/api/together?actor=" + who;
    String tag = store.has("data:/api/together") ? etags.get(reqPath) : null;
    byte[] bytes = exchange(reqPath, "GET", null, null, 4 * 1024 * 1024, tag);
    if (bytes == null) return null;
    if (!signedIn()) throw new ApiError("Open our little door again to sync.", 401);
    JSONObject result;
    try {
      result = new JSONObject(new String(bytes, StandardCharsets.UTF_8));
    } catch (Exception error) {
      throw new ApiError("The server returned an unexpected response. Please try again.", 502);
    }
    store.snapshot("/api/together", result);
    return cached("/api/together", false);
  }

  public JSONObject location(JSONObject body) throws Exception {return json("/api/location",body==null?"GET":"POST",body==null?null:body.toString(),body==null?null:"application/json");}

  public void registerPushDevice(String actor) {
    if (!connected() || !signedIn() || actor == null || actor.isEmpty()) return;
    try {
      SharedPreferences p = context.getSharedPreferences("preferences", Context.MODE_PRIVATE);
      String deviceId = p.getString("native-push-device-id", "");
      if (deviceId.isEmpty()) {
        deviceId = "android-" + UUID.randomUUID().toString();
        p.edit().putString("native-push-device-id", deviceId).apply();
      }
      JSONObject body = OfflineStore.json(
          "action", "registerDevice",
          "actor", actor,
          "platform", "android",
          "token", deviceId);
      json("/api/push", "POST", body.toString(), "application/json");
    } catch (Exception ignored) {
    }
  }

  public byte[] voiceAudio(String id) throws Exception {
    if (id == null || id.isEmpty()) throw new IOException("Voice note not found.");
    String key = "voice:" + id;
    byte[] saved = store.bytes(key);
    if (saved != null && saved.length >= 64) return saved;
    if (!connected() || !signedIn()) throw new IOException("Connect to listen to this voice note.");
    byte[] fetched = exchange("/api/together?voiceNote=" + URLEncoder.encode(id, "UTF-8"), "GET", null, null, 400 * 1024);
    if (fetched == null || fetched.length < 64) throw new IOException("Voice note unavailable.");
    store.bytes(key, fetched);
    return fetched;
  }

  synchronized String webCookie(){return signedIn()?cookie:"";}
  public JSONObject post(String path, JSONObject body) throws Exception {
    if (!canOpen()) throw new ApiError("Open our little door again.", 401);
    if (path.equals("/api/music")
        || path.equals("/api/together")
        || path.equals("/api/memories")
        || path.equals("/api/journal")
        || path.equals("/api/keepsakes")) {
      JSONObject entry = store.enqueue(path, body);
      syncPending();
      JSONObject remaining = store.entry(entry.getString("id"));
      if (remaining != null && !remaining.optString("status").equals("pending"))
        throw new ApiError(remaining.optString("error"), remaining.optInt("code", 409));
      JSONObject result = cached(path.equals("/api/memories") ? "/memories.json" : path, !connected());
      // Other outbox rows do not determine the outcome of this particular send.
      if (result != null) result.put("_pending", remaining != null);
      return result;
    }
    if (path.equals("/api/translation")) {
      if (!connected() || !signedIn()) {
        JSONObject saved =
            store.read("translation:" + OfflineStore.hash(OfflineStore.canonical(body)));
        if (saved != null) return saved;
        throw new ApiError(
            "New translations need internet. Your saved translations are available in history.", 0);
      }
      JSONObject result = json(path, "POST", body.toString(), "application/json");
      store.saveTranslation(body, result);
      return result;
    }
    return json(path, "POST", body.toString(), "application/json");
  }

  static String saveLabel(JSONObject result) {
    if (result == null) return "Waiting for connection";
    if (!result.optBoolean("_pending")) return "Saved";
    return result.optBoolean("_offline") || result.optBoolean("_needsSignIn")
        ? "Waiting for connection" : "Sending";
  }

  /** A short-lived game ticket; deliberately bypasses the offline mutation outbox. */
  public JSONObject gamesSession(String actor) throws Exception {
    if (!"asnat".equals(actor) && !"youssef".equals(actor))
      throw new ApiError("Choose a profile before opening Games.", 400);
    if (!signedIn()) throw new ApiError("Reconnect with our code to play together.", 401);
    if (!connected()) throw new ApiError("Games needs an internet connection.", 0);
    return json("/api/games-session", "POST", new JSONObject().put("actor", actor).toString(), "application/json");
  }

  boolean connected() {
    if (onlineOverride != null) return onlineOverride;
    ConnectivityManager manager =
        (ConnectivityManager) context.getSystemService(Context.CONNECTIVITY_SERVICE);
    NetworkCapabilities capabilities = manager.getNetworkCapabilities(manager.getActiveNetwork());
    return capabilities != null
        && capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
        && capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED);
  }

  boolean canOpen() {
    return signedIn() || store.unlocked();
  }

  JSONObject cached(String path, boolean offline) throws Exception {
    JSONObject data = store.projected(path);
    if (data != null) {
      data.put("_offline", offline);
      data.put("_needsSignIn", !signedIn());
    }
    return data;
  }

  void syncPending() throws Exception {
    if (!connected() || !signedIn() || !store.unlocked()) return;
    synchronized (syncing) {
      if (System.currentTimeMillis() < (retryAt.containsKey(base) ? retryAt.get(base) : 0)) return;
      if (!syncing.add(base)) return;
    }
    try {
      store.retryHeartConflicts();
      int heartBatches = 0;
      while (true) {
        store.sealHeartBatches();
        JSONArray items = store.queue();
        if (items.length() == 0) break;
        if (!store.unlocked() || !signedIn() || Thread.currentThread().isInterrupted()) break;
        JSONObject entry = items.getJSONObject(0);
        if (!entry.optString("status").equals("pending")) {
          entry = null;
          for (int i = 1; i < items.length(); i++) {
            JSONObject candidate = items.getJSONObject(i);
            if (candidate.optString("status").equals("pending")
                && candidate.optString("path").equals("/api/together")
                && java.util.Arrays.asList(
                        "sendHeart",
                        "sendMessage",
                        "closeMessage",
                        "pinMessage",
                        "answerPrompt",
                        "addCustomPrompt",
                        "removeCustomPrompt",
                        "setStatusNote",
                        "sendNudge",
                        "saveDateIdea",
                        "removeDateIdea",
                        "pickDateIdea",
                        "sendVoiceNote",
                        "markVoiceNoteListened",
                        "removeVoiceNote")
                    .contains(candidate.getJSONObject("body").optString("action"))) {
              entry = candidate;
              break;
            }
          }
          if (entry == null) break;
        }
        String path = entry.getString("path");
        boolean heart =
            path.equals("/api/together")
                && entry.getJSONObject("body").optString("action").equals("sendHeart");
        if (heart && heartBatches++ >= 12) break;
        try {
          String postPath = path;
          if (postPath.equals("/api/together")) {
            String who = context.getSharedPreferences("preferences", Context.MODE_PRIVATE).getString("person", "");
            if (!who.isEmpty()) postPath = "/api/together?actor=" + who;
          }
          JSONObject response =
              json(postPath, "POST", store.mappedBody(entry).toString(), "application/json");
          store.acknowledge(entry, response);
        } catch (ApiError error) {
          synchronized (syncing) {
            retryAt.put(base, System.currentTimeMillis() + 1500);
          }
          if (heart && error.status == 409) {
            try {
              JSONObject receipt =
                  json(
                      "/api/together?heartOperation="
                          + entry.getJSONObject("body").getString("operationId"),
                      "GET",
                      null,
                      null);
              if (store.reconcileHeart(entry, receipt)) continue;
            } catch (IOException ignored) {
            }
            // A repository race is retried automatically; it must not block every queued change.
            break;
          }
          if (error.status == 429
              && entry.getJSONObject("body").optString("action").equals("sendMessage")) {
            store.block(entry.getString("id"), error.getMessage(), 429);
            continue;
          }
          if (error.status == 401
              || error.status == 0
              || error.status >= 500
              || error.status == 429) break;
          store.block(entry.getString("id"), error.getMessage(), error.status);
          try {
            store.snapshot(path, json(path, "GET", null, null));
          } catch (Exception ignored) {
          }
          break;
        } catch (IOException error) {
          synchronized (syncing) {
            retryAt.put(base, System.currentTimeMillis() + 5000);
          }
          break;
        }
      }
    } finally {
      synchronized (syncing) {
        syncing.remove(base);
      }
    }
  }

  /** Download every referenced image, including content on screens never opened. */
  int prefetchMedia() {
    Set<String> urls = new LinkedHashSet<>();
    JSONObject album = store.base("/memories.json");
    collectImages(album, urls);
    if (album != null && album.optJSONArray("photos") != null)
      for (int i = 0; i < album.optJSONArray("photos").length(); i++) {
        JSONObject photo = album.optJSONArray("photos").optJSONObject(i);
        if (photo != null && !photo.optString("id").isEmpty()) urls.add(photoURL(photo));
      }
    collectImages(store.base("/api/music"), urls);
    collectImages(store.base("/api/daily-memory"), urls);
    JSONObject together = store.base("/api/together");
    if (together != null) {
      JSONArray items = together.optJSONArray("bucketList");
      if (items != null)
        for (int i = 0; i < items.length(); i++) {
          String id = items.optJSONObject(i).optString("photoId", "");
          if (!id.isEmpty() && !id.equals("null"))
            urls.add("/api/together-photo?kind=bucket&id=" + id);
        }
    }
    JSONObject journal = store.base("/api/journal");
    JSONArray recipes = journal == null ? null : journal.optJSONArray("recipes");
    if (recipes != null)
      for (int i = 0; i < recipes.length(); i++) {
        JSONObject recipe = recipes.optJSONObject(i);
        String id = recipe == null ? "" : recipe.optString("photoId", "");
        if (!id.isEmpty() && !id.equals("null")) urls.add("/api/journal?photo=" + id);
      }
    List<String> pendingUrls = new ArrayList<>();
    for (String url : urls) {
      if (!hasImageCached(url, album)) pendingUrls.add(url);
    }
    if (pendingUrls.isEmpty()) return 0;
    int poolSize = Math.min(3, pendingUrls.size());
    ExecutorService pool = Executors.newFixedThreadPool(poolSize);
    List<Future<Boolean>> futures = new ArrayList<>(pendingUrls.size());
    for (String url : pendingUrls) {
      futures.add(pool.submit(() -> {
        if (Thread.currentThread().isInterrupted()) return false;
        try {
          image(url);
          return true;
        } catch (Exception error) {
          return false;
        }
      }));
    }
    pool.shutdown();
    int missing = 0;
    for (Future<Boolean> future : futures) {
      try {
        if (!Boolean.TRUE.equals(future.get())) missing++;
      } catch (InterruptedException error) {
        pool.shutdownNow();
        Thread.currentThread().interrupt();
        break;
      } catch (Exception error) {
        missing++;
      }
    }
    return missing;
  }

  private boolean hasImageCached(String url, JSONObject savedMemories) {
    if (url == null || url.isEmpty()) return true;
    if (verifiedMedia.contains(url)) return true;
    String name = url.startsWith(base + "/") ? url.substring(base.length()) : url;
    if (name.startsWith("assets/")) name = "/" + name;
    String bundled = name;
    String cacheName = name;
    boolean original = true;
    if (name.startsWith("/api/together-photo?kind=memory&id=")) {
      String id = android.net.Uri.parse(name).getQueryParameter("id");
      JSONArray photos = savedMemories == null ? null : savedMemories.optJSONArray("photos");
      if (photos != null)
        for (int i = 0; i < photos.length(); i++) {
          JSONObject photo = photos.optJSONObject(i);
          if (photo != null && photo.optString("id").equals(id)) {
            bundled = "/" + photo.optString("src");
            cacheName = bundled;
            original = !photo.has("revision");
            break;
          }
        }
    }
    if (bundled.startsWith("/assets/") && !bundled.contains("..")) {
      try (InputStream stream = context.getAssets().open("default/" + bundled.substring(8))) {
        verifiedMedia.add(url);
        return true;
      } catch (IOException ignored) {
      }
    }
    if (store.has("image:" + cacheName)) {
      verifiedMedia.add(url);
      return true;
    }
    if (original && !cacheName.equals(name)) {
      String id = android.net.Uri.parse(name).getQueryParameter("id");
      if (store.has("image:/api/together-photo?kind=memory&id=" + id)) {
        verifiedMedia.add(url);
        return true;
      }
    }
    return false;
  }

  private void collectImages(Object data, Set<String> urls) {
    if (data instanceof JSONObject) {
      JSONObject object = (JSONObject) data;
      Iterator<String> keys = object.keys();
      while (keys.hasNext()) {
        String key = keys.next();
        Object value = object.opt(key);
        if (value instanceof String
            && (key.equals("src")
                || key.equals("artworkUrl")
                || key.equals("artwork")
                || key.equals("image"))
            && !((String) value).isEmpty()) urls.add((String) value);
        else collectImages(value, urls);
      }
    } else if (data instanceof JSONArray) {
      JSONArray list = (JSONArray) data;
      for (int i = 0; i < list.length(); i++) collectImages(list.opt(i), urls);
    }
  }

  private JSONObject json(String path, String method, String body, String type) throws Exception {
    byte[] bytes = exchange(path, method, body, type, 4 * 1024 * 1024);
    try {
      return new JSONObject(new String(bytes, StandardCharsets.UTF_8));
    } catch (Exception error) {
      throw new ApiError("The server returned an unexpected response. Please try again.", 502);
    }
  }

  public byte[] image(String url) throws Exception {
    String name = url.startsWith(base + "/") ? url.substring(base.length()) : url;
    if (name.startsWith("assets/")) name = "/" + name;
    String bundled = name;
    String cacheName = name;
    boolean original = true;
    if (name.startsWith("/api/together-photo?kind=memory&id=")) {
      String id = android.net.Uri.parse(name).getQueryParameter("id");
      JSONObject savedMemories = store.projected("/memories.json");
      JSONArray photos = savedMemories == null ? null : savedMemories.optJSONArray("photos");
      if (photos != null)
        for (int i = 0; i < photos.length(); i++) {
          JSONObject photo = photos.optJSONObject(i);
          if (photo != null && photo.optString("id").equals(id)) {
            bundled = "/" + photo.optString("src");
            cacheName = bundled;
            original = !photo.has("revision");
            break;
          }
        }
    }
    if (bundled.startsWith("/assets/") && !bundled.contains("..")) {
      try {
        byte[] assetBytes = read(context.getAssets().open("default/" + bundled.substring(8)), 12 * 1024 * 1024);
        verifiedMedia.add(url);
        return assetBytes;
      } catch (FileNotFoundException ignored) {
      }
    }
    byte[] saved = store.bytes("image:" + cacheName);
    if (saved == null && original && !cacheName.equals(name)) {
      String id = android.net.Uri.parse(name).getQueryParameter("id");
      saved = store.bytes("image:/api/together-photo?kind=memory&id=" + id);
    }
    if (saved != null) {
      verifiedMedia.add(url);
      return saved;
    }
    if (!connected())
      throw new IOException("This image hasn't finished saving for offline use yet.");
    byte[] result = fetchImage(name);
    store.bytes("image:" + cacheName, result);
    verifiedMedia.add(url);
    return result;
  }

  static String photoURL(JSONObject photo) {
    String id = photo.optString("id");
    return photo.optString("src").startsWith("assets/photos/") && !id.isEmpty()
        ? "/api/together-photo?kind=memory&id="
            + id
            + "&v="
            + photo.optString("revision", photo.optString("contentHash", id))
        : photo.optString("src");
  }

  private byte[] fetchImage(String url) throws Exception {
    URI uri = new URI(url);
    if (!uri.isAbsolute())
      return exchange(url.startsWith("/") ? url : "/" + url, "GET", null, null, 12 * 1024 * 1024);
    if (url.startsWith(base + "/"))
      return exchange(url.substring(base.length()), "GET", null, null, 12 * 1024 * 1024);
    // Catalog artwork is the only third-party resource fetched. Never send our cookie to it.
    if (!"https".equals(uri.getScheme())
        || uri.getHost() == null
        || !uri.getHost().endsWith(".mzstatic.com")
        || uri.getRawUserInfo() != null) throw new IOException("Image unavailable.");
    HttpURLConnection connection = (HttpURLConnection) uri.toURL().openConnection();
    connection.setConnectTimeout(12000);
    connection.setReadTimeout(15000);
    connection.setInstanceFollowRedirects(false);
    try {
      if (connection.getResponseCode() != 200) throw new IOException("Image unavailable.");
      return read(connection.getInputStream(), 8 * 1024 * 1024);
    } finally {
      connection.disconnect();
    }
  }

  private byte[] exchange(String path, String method, String body, String type, int limit)
      throws Exception {
    return exchange(path, method, body, type, limit, null);
  }

  private byte[] exchange(
      String path, String method, String body, String type, int limit, String ifNoneMatch)
      throws Exception {
    if (!path.startsWith("/") || path.startsWith("//") || path.contains("\\"))
      throw new IOException("Invalid request.");
    URL target = new URL(base + path);
    HttpURLConnection connection = (HttpURLConnection) target.openConnection();
    connection.setRequestMethod(method);
    connection.setConnectTimeout(15000);
    connection.setReadTimeout("POST".equals(method) ? 60000 : 20000);
    connection.setInstanceFollowRedirects(false);
    connection.setUseCaches(false);
    connection.setRequestProperty("Accept", "application/json");
    connection.setRequestProperty("Cache-Control", "no-store");
    connection.setRequestProperty("User-Agent", userAgent());
    connection.setRequestProperty("Origin", base);
    if (ifNoneMatch != null && !ifNoneMatch.isEmpty() && "GET".equals(method)) {
      connection.setRequestProperty("If-None-Match", ifNoneMatch);
    }
    final String sentCookie;
    final String sentSession = prefs.getString("session", "");
    synchronized (this) {
      sentCookie = signedIn() ? cookie : "";
      if (!sentCookie.isEmpty()) connection.setRequestProperty("Cookie", sentCookie);
    }
    String cleanPath = path.contains("?") ? path.substring(0, path.indexOf('?')) : path;
    if ("POST".equals(method)) {
      for (String k : new ArrayList<>(etags.keySet())) {
        if (k.equals(cleanPath) || k.startsWith(cleanPath + "?")) etags.remove(k);
      }
    }
    if (cleanPath.equals("/api/location")) connection.setRequestProperty("X-Asechka-Location", "1");
    if (cleanPath.equals("/api/camera")) connection.setRequestProperty("X-Asechka-Camera", "1");
    if (cleanPath.equals("/api/journal")) connection.setRequestProperty("X-Asechka-Journal", "1");
    if (cleanPath.equals("/api/keepsakes")) connection.setRequestProperty("X-Asechka-Keepsakes", "1");
    if (cleanPath.equals("/api/music")) connection.setRequestProperty("X-Asechka-Music", "1");
    if (cleanPath.equals("/api/memories")) connection.setRequestProperty("X-Asechka-Memories", "1");
    if (cleanPath.equals("/api/together")) connection.setRequestProperty("X-Asechka-Together", "1");
    if (cleanPath.equals("/api/games-session")) connection.setRequestProperty("X-Asechka-Games", "1");
    if (cleanPath.equals("/api/push")) connection.setRequestProperty("X-Asechka-Push", "1");
    if (cleanPath.equals("/api/translation"))
      connection.setRequestProperty("X-Asechka-Translation", "1");
    try {
      if (body != null) {
        byte[] encoded = body.getBytes(StandardCharsets.UTF_8);
        connection.setDoOutput(true);
        connection.setFixedLengthStreamingMode(encoded.length);
        connection.setRequestProperty("Content-Type", type);
        try (OutputStream out = connection.getOutputStream()) {
          out.write(encoded);
        }
      }
      int code = connection.getResponseCode();
      captureCookies(connection);
      if (code == 304) {
        String freshTag = connection.getHeaderField("ETag");
        if (freshTag != null && !freshTag.isEmpty()) etags.put(path, freshTag);
        return null;
      }
      if (path.equals("/api/logout") && code == 303) return new byte[0];
      if (code == 401 || code == 303 && "/login".equals(connection.getHeaderField("Location"))) {
        synchronized (this) {
          if (!path.equals("/api/session")
              && sentCookie.equals(cookie)
              && sentSession.equals(prefs.getString("session", ""))) clearSession();
        }
        String message = "Unlock our little door again to see our memories.";
        try {
          message =
              new JSONObject(
                      new String(read(connection.getErrorStream(), 16384), StandardCharsets.UTF_8))
                  .optString("error", message);
        } catch (Exception ignored) {
        }
        throw new ApiError(message, 401);
      }
      if (code < 200 || code >= 300) {
        String message =
            code == 429
                ? "Give it a little moment, then try again."
                : "Our connection needs a moment. Please try again.";
        try {
          message =
              new JSONObject(
                      new String(read(connection.getErrorStream(), 16384), StandardCharsets.UTF_8))
                  .optString("error", message);
        } catch (Exception ignored) {
        }
        throw new ApiError(message, code);
      }
      if ("GET".equals(method)) {
        String freshTag = connection.getHeaderField("ETag");
        if (freshTag != null && !freshTag.isEmpty()) etags.put(path, freshTag);
      }
      return read(connection.getInputStream(), limit);
    } catch (SocketTimeoutException error) {
      throw new ApiError(
          "The connection is taking longer. Your edits are still here; try again.", 0);
    } finally {
      connection.disconnect();
    }
  }

  private static byte[] read(InputStream in, int limit) throws IOException {
    if (in == null) return new byte[0];
    try (InputStream input = in;
        ByteArrayOutputStream output = new ByteArrayOutputStream()) {
      byte[] buffer = new byte[8192];
      int count;
      while ((count = input.read(buffer)) != -1) {
        if (output.size() + count > limit) throw new IOException("The response was too large.");
        output.write(buffer, 0, count);
      }
      return output.toByteArray();
    }
  }
}
