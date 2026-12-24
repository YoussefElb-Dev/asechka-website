package app.asechka.android;

import android.animation.ValueAnimator;
import android.app.*;
import android.content.*;
import android.content.res.ColorStateList;
import android.content.res.Configuration;
import android.graphics.*;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.RippleDrawable;
import android.net.ConnectivityManager;
import android.net.Network;
import android.net.NetworkCapabilities;
import android.net.Uri;
import android.os.*;
import android.text.InputType;
import android.transition.ChangeBounds;
import android.transition.TransitionManager;
import android.view.*;
import android.view.animation.OvershootInterpolator;
import android.view.animation.PathInterpolator;
import android.view.inputmethod.InputMethodManager;
import android.widget.*;
import app.asechka.android.Compat.Consumer;
import java.io.*;
import java.net.URLEncoder;
import java.util.*;
import java.util.concurrent.*;
import org.json.*;

/** Entirely native Android UI. There are no HTML screens or JavaScript bridges. */
public class MainActivity extends Activity implements SocialFeed.Host {
  private Ui u;
  private AppUpdater updater;
  private ApiClient api;
  private Images images;
  private BookViews book;
  private GamesView games;
  private String gameInvite = "";
  private HomeExtras homeExtras;
  private LiveLocationCard liveLocationCard;
  LiveLocationCard locationCard(){liveLocationCard=new LiveLocationCard(this,api);return liveLocationCard;}
  @Override public void onRequestPermissionsResult(int request,String[] permissions,int[] results){super.onRequestPermissionsResult(request,permissions,results);if(request==LiveLocationCard.PERMISSION&&liveLocationCard!=null)liveLocationCard.permission(results);}

  private HomeExtras.HeartRain heartRain;

  HomeExtras.HeartRain hearts() {
    if (heartRain == null) heartRain = new HomeExtras.HeartRain(this);
    return heartRain;
  }

  void raiseHearts() {
    if (heartRain != null) heartRain.raise();
  }

  private final Runnable flushHearts = this::flushHeartQueue;

  private void flushHeartQueue() {
    if (api == null || !api.connected() || !api.signedIn()) return;
    socialWrites.execute(
        () -> {
          try {
            api.syncPending();
          } catch (Exception ignored) {
          }
          main.post(
              () -> {
                if (homeExtras != null) homeExtras.update();
                if (appUnlocked) updateConnection("");
              });
        });
  }

  private final Handler main = new Handler(Looper.getMainLooper());
  private final ExecutorService work = Executors.newFixedThreadPool(4);
  private JSONObject memories, music, together, daily;
  private LinearLayout root, content, bottom, navDock;
  private TextView sectionChip;
  private ScrollView scroll;
  private FrameLayout stage, stageContent;
  private View navActivePill;
  private NavPillView navPillView;
  private ViewTreeObserver.OnPreDrawListener navPreDrawListener;
  private int navPillWidth, lastNavIndex;
  private LinearLayout[] navTabs;
  private ImageView[] navIcons;
  private TextView[] navLabels;
  private Glyph[] navActiveGlyphs, navInactiveGlyphs;
  private SocialFeed feed, homeFeed, memoriesFeed;
  private Runnable activeConversationRefresh;
  private final ExecutorService socialWrites = Executors.newSingleThreadExecutor();
  private boolean savedPosts;
  private String photoSection = "all";
  private int memoryFilter = 0;
  private String memorySearch = "";
  private TextView notice;
  private Dialog activeDialog;
  private PlanEditor planEditor;
  private MemoryEditor memoryEditor;
  private int photoLimit = 8, quoteLimit = 12;
  private long quoteDue;
  private int screen, memoryTab, filter, epoch, pending, quoteIndex, localHearts, hintIndex;
  private boolean started, refreshing, mutating, quotePaused, choosingProfile;
  // UI access lasts for this foreground visit only; encrypted sync credentials stay intact.
  private boolean appUnlocked;
  private boolean refreshAgain;
  private long accessEpoch;
  private boolean biometricBusy;
  private boolean waitingForPhoneLock;
  private Dialog entryGate;
  private BiometricDoor biometrics;
  private int navigationInset;
  private volatile boolean prefetching;
  private String connectionMessage = "Opening our little universe…";
  private TextView quoteText, quoteCounter, timer;
  private ImageView quoteArtwork;
  private int quoteArtworkIndex = -1;
  private Button quotePauseButton;
  private final String[] labels = {"Home", "Memories", "Music", "Our days", "Words", "Quotes", "Games"};
  private final String[] languageIds = {"ar-EG", "ru", "he", "fr", "es"};
  private final String[] languageNames = {
    "Egyptian Arabic · مصري",
    "Russian · Русский",
    "Hebrew · עברית",
    "French · Français",
    "Spanish · Español"
  };
  private String wordDraft = "";
  private int sourceChoice, toneChoice, speakerChoice = 2, recipientChoice = 2;
  private boolean[] targetChoices = {true, true, true, true, true};
  private JSONObject translations;
  static final long REFRESH_INTERVAL = 60000;
  private ConnectivityManager.NetworkCallback networkCallback;
  private long lastSyncedAt;
  private final Runnable updateCheck = () -> { if (started && appUnlocked && updater != null) updater.check(false); };
  private final Runnable saveWords = () -> persistWords();
  private final Runnable poll =
      new Runnable() {
        public void run() {
          if (started && appUnlocked && api.canOpen() && !mutating) refresh(false);
          main.postDelayed(this, REFRESH_INTERVAL);
        }
      };
  private Messages messages;
  private final DateNightSection dateNight = new DateNightSection();
  private volatile boolean pushDeviceRegistered;
  private int widgetBgTarget = -1;
  private Runnable widgetBgCallback;

  void pickWidgetBackground(int kind, Runnable onUpdated) {
    widgetBgTarget = kind;
    widgetBgCallback = onUpdated;
    Intent picker = new Intent(Intent.ACTION_OPEN_DOCUMENT);
    picker.addCategory(Intent.CATEGORY_OPENABLE);
    picker.setType("image/*");
    try {
      startActivityForResult(picker, 122);
    } catch (Exception ignored) {
      Toast.makeText(this, "No photo picker available on this phone.", Toast.LENGTH_SHORT).show();
    }
  }
  private TogetherSocket togetherSocket;
  private volatile boolean liveConnected;
  private boolean heartRefreshing;
  private String lastTogetherSig = "";
  private void pullTogetherNow() {
    if (!started || !appUnlocked || api == null || !api.canOpen() || !api.connected() || heartRefreshing) return;
    if (homeExtras != null && homeExtras.isTappingHearts()) return;
    heartRefreshing = true;
    work.execute(
        () -> {
          boolean changed = false;
          boolean fetched = false;
          try {
            int pendingBefore = api.store.pending();
            api.syncPending();
            JSONObject latestTogether = api.getTogetherIfChanged();
            if (latestTogether != null) {
              fetched = true;
              String sig = latestTogether.toString();
              if (!sig.equals(lastTogetherSig)) {
                lastTogetherSig = sig;
                changed = true;
              }
              together = latestTogether;
              SyncJob.notifyPartnerUpdates(MainActivity.this, latestTogether);
            } else if (api.signedIn() && api.connected()) {
              fetched = true;
              if (api.store.pending() != pendingBefore) {
                JSONObject cachedTogether = api.cached("/api/together", false);
                if (cachedTogether != null) {
                  together = cachedTogether;
                  lastTogetherSig = cachedTogether.toString();
                  changed = true;
                }
              }
            }
          } catch (Exception ignored) {
          }
          final boolean didChange = changed;
          final boolean didFetch = fetched;
          main.post(
              () -> {
                heartRefreshing = false;
                if (didFetch) {
                  lastSyncedAt = System.currentTimeMillis();
                  prefs().edit().putLong("last-synced-at", lastSyncedAt).apply();
                }
                if (didChange) {
                  if (homeExtras != null) homeExtras.update();
                  if (messages != null) messages.check();
                  if (appUnlocked) updateConnection("");
                  UniverseWidgets.updateAll(MainActivity.this);
                }
              });
        });
  }
  private void updateLiveSocket() {
    if (api == null) return;
    if (togetherSocket == null) {
      togetherSocket = new TogetherSocket(api, new TogetherSocket.Listener() {
        public void onConnected(boolean live) {
          liveConnected = live;
          main.post(() -> { if (appUnlocked) updateConnection(""); });
        }
        public void onSync() {
          main.post(() -> pullTogetherNow());
        }
      });
    }
    boolean shouldRun = started && appUnlocked && api.canOpen() && api.signedIn() && api.connected();
    togetherSocket.setActive(shouldRun);
  }
  void sendQuickNudge(View anchor) {
    if (homeExtras != null) homeExtras.sendNudge(anchor, "");
  }
  private final Runnable heartPoll =
      new Runnable() {
        public void run() {
          pullTogetherNow();
          main.postDelayed(this, liveConnected ? 10000 : 2500);
        }
      };
  private final Runnable clock =
      new Runnable() {
        public void run() {
          if (started && appUnlocked) {
            updateTimer();
            if ((screen == 0 || screen == 5)
                && !quotePaused
                && motion()
                && activeDialog == null
                && quoteText != null
                && quoteText.getGlobalVisibleRect(new android.graphics.Rect())
                && android.os.SystemClock.uptimeMillis() >= quoteDue) nextQuote(1);
          }
          main.postDelayed(this, 1000);
        }
      };

  @Override
  public void onCreate(Bundle state) {
    super.onCreate(state);
    u = new Ui(this);
    updater = new AppUpdater(this);
    api = new ApiClient(this);
    lastSyncedAt = prefs().getLong("last-synced-at", 0);
    biometrics = new BiometricDoor(this, api.store);
    images = new Images(api);
    book = new BookViews(this, api, images, work, this::compressPhoto);
    if (state != null) {
      screen = state.getInt("screen");
      memoryTab = state.getInt("memoryTab");
      wordDraft = state.getString("words", "");
    }
    readGameInvitation(getIntent());
    if (hasProfile()) openStart();
    else showIdentity();
    main.post(clock);
    main.postDelayed(poll, REFRESH_INTERVAL);
    main.postDelayed(heartPoll, 2000);
    networkCallback =
        new ConnectivityManager.NetworkCallback() {
          @Override
          public void onLost(Network network) {
            main.post(
                () -> {
                  if (root != null) updateConnection("");
                });
          }

          @Override
          public void onCapabilitiesChanged(Network network, NetworkCapabilities caps) {
            if (caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED))
              main.post(
                  () -> {
                    if (started && appUnlocked && api.canOpen()) refresh(false);
                  });
          }
        };
    ConnectivityManager connectivity = (ConnectivityManager) getSystemService(CONNECTIVITY_SERVICE);
    if (connectivity != null) {
      try {
        if (Build.VERSION.SDK_INT >= 24) connectivity.registerDefaultNetworkCallback(networkCallback);
        else
          connectivity.registerNetworkCallback(
              new android.net.NetworkRequest.Builder()
                  .addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
                  .build(),
              networkCallback);
      } catch (Exception ignored) {
        networkCallback = null;
      }
    } else {
      networkCallback = null;
    }
    if (api.canOpen()) SyncJob.schedule(this);
  }

  @Override
  protected void onResume() {
    super.onResume();
    started = true;
    if (updater != null) { updater.resume(); main.removeCallbacks(updateCheck); main.postDelayed(updateCheck, 5000); }
    if(api!=null&&api.canOpen())LiveLocationCard.resumeService(this,api);
    if (root != null) {
      if (!biometrics.enabled()) appUnlocked = true;
      else if (!appUnlocked) {
        showEntryGate();
        unlockBiometricGate();
      }
    }
    getWindow().clearFlags(WindowManager.LayoutParams.FLAG_SECURE);
    if (entryGate != null) entryGate.getWindow().clearFlags(WindowManager.LayoutParams.FLAG_SECURE);
    quoteDue = android.os.SystemClock.uptimeMillis() + 8000;
    if (root != null) root.invalidate();
    if (appUnlocked && api != null && api.canOpen() && root != null) refresh(false);
    updateLiveSocket();
    if (appUnlocked && screen == 6 && games != null) games.activate();
  }

  @Override
  protected void onPause() {
    main.removeCallbacks(updateCheck);
    if (updater != null) updater.pause();
    started = false;
    if (togetherSocket != null) togetherSocket.setActive(false);
    if (games != null) games.suspend();
    if (messages != null) messages.suspend();
    accessEpoch++;
    appUnlocked = biometrics == null || !biometrics.enabled();
    biometricBusy = false;
    if (biometrics != null) biometrics.cancel();
    getWindow().addFlags(WindowManager.LayoutParams.FLAG_SECURE);
    if (heartRain != null) heartRain.stop();
    if (root != null && !appUnlocked && !isFinishing()) showEntryGate();
    if (entryGate != null) entryGate.getWindow().addFlags(WindowManager.LayoutParams.FLAG_SECURE);
    if (api != null && api.canOpen()) flushHearts.run();
    persistWords();
    super.onPause();
  }

  @Override
  protected void onDestroy() {
    if (togetherSocket != null) togetherSocket.close();
    if (updater != null) updater.close();
    if (games != null) games.close();
    if (messages != null) messages.close();
    dateNight.close();
    accessEpoch++;
    if (entryGate != null) {
      entryGate.dismiss();
      entryGate = null;
    }
    if (networkCallback != null) {
      try {
        ConnectivityManager cm = (ConnectivityManager) getSystemService(CONNECTIVITY_SERVICE);
        if (cm != null) cm.unregisterNetworkCallback(networkCallback);
      } catch (Exception ignored) {}
    }
    root = null;
    epoch++;
    main.removeCallbacksAndMessages(null);
    work.shutdownNow();
    socialWrites.shutdown();
    if (book != null) book.close();
    if (homeExtras != null) homeExtras.close();
    if (heartRain != null) heartRain.stop();
    images.close();
    if (activeDialog != null) activeDialog.dismiss();
    super.onDestroy();
  }

  @Override
  protected void onSaveInstanceState(Bundle out) {
    super.onSaveInstanceState(out);
    out.putInt("screen", screen);
    out.putInt("memoryTab", memoryTab);
    out.putString("words", wordDraft);
  }

  @Override
  public void onConfigurationChanged(Configuration config) {
    super.onConfigurationChanged(config);
    u = new Ui(this);
    if (entryGate != null) return;
    if (activeDialog == null) {
      if (choosingProfile) showIdentity();
      else if (root != null) {
        int y = scroll.getScrollY();
        showShell();
        scroll.post(() -> scroll.scrollTo(0, y));
      } else showLogin();
    }
  }

  @Override
  public void onBackPressed() {
    if (!appUnlocked && !choosingProfile) {
      moveTaskToBack(true);
      return;
    }
    if (choosingProfile && hasProfile()) {
      openStart();
      return;
    }
    if (screen == 6 && games != null && games.back()) return;
    if (screen != 0 && api.canOpen() && root != null) {
      select(0);
    } else super.onBackPressed();
  }

  private void mount(LinearLayout view) {
    view.setBackgroundColor(Ui.BG);
    if (Build.VERSION.SDK_INT >= 30) {
      view.setOnApplyWindowInsetsListener(
          (v, insets) -> {
            android.graphics.Insets sys =
                insets.getInsets(WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout());
            android.graphics.Insets ime = insets.getInsets(WindowInsets.Type.ime());
            navigationInset = sys.bottom;
            boolean keyboard = ime.bottom > sys.bottom;
            v.setPadding(
                sys.left,
                sys.top,
                sys.right,
                root == view ? (keyboard ? ime.bottom : 0) : Math.max(sys.bottom, ime.bottom));
            if (root == view && navDock != null) {
              navDock.setVisibility(keyboard ? View.GONE : View.VISIBLE);
              navDock.setPadding(u.dp(14), u.dp(4), u.dp(14), navBottomPad(sys.bottom));
            }
            return insets;
          });
    } else {
      view.setOnApplyWindowInsetsListener(
          (v, insets) -> {
            int systemBottom = insets.getStableInsetBottom();
            int keyboardBottom = insets.getSystemWindowInsetBottom();
            boolean keyboard = keyboardBottom > systemBottom + u.dp(100);
            v.setPadding(
                insets.getSystemWindowInsetLeft(),
                insets.getSystemWindowInsetTop(),
                insets.getSystemWindowInsetRight(),
                root == view ? (keyboard ? keyboardBottom : 0) : keyboardBottom);
            navigationInset = systemBottom;
            if (root == view && navDock != null) {
              navDock.setVisibility(keyboard ? View.GONE : View.VISIBLE);
              navDock.setPadding(u.dp(14), u.dp(4), u.dp(14), navBottomPad(navigationInset));
            }
            return insets;
          });
    }
    setContentView(view);
    configureEdgeToEdge();
    view.requestApplyInsets();
  }

  private void configureEdgeToEdge() {
    android.view.Window w = getWindow();
    if (w == null) return;
    View decor = w.getDecorView();
    w.setNavigationBarColor(Build.VERSION.SDK_INT < 26 ? Ui.INK : Color.TRANSPARENT);
    if (Build.VERSION.SDK_INT >= 29) {
      w.setNavigationBarContrastEnforced(false);
    }
    if (Build.VERSION.SDK_INT >= 30) {
      w.setDecorFitsSystemWindows(false);
      android.view.WindowInsetsController ctrl = decor != null ? w.getInsetsController() : null;
      if (ctrl != null) {
        ctrl.setSystemBarsAppearance(
            android.view.WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS
                | android.view.WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS,
            android.view.WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS
                | android.view.WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS);
      }
    } else if (decor != null) {
      int flags = View.SYSTEM_UI_FLAG_LAYOUT_STABLE | View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION;
      if (Build.VERSION.SDK_INT >= 23) flags |= View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR;
      if (Build.VERSION.SDK_INT >= 26) flags |= View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR;
      decor.setSystemUiVisibility(flags);
    }
  }

  private void clearFeedCache(int mode) {
    if (mode == -1 || mode == 0) {
      if (homeFeed != null && stageContent != null) stageContent.removeView(homeFeed);
      if (feed == homeFeed) feed = null;
      homeFeed = null;
    }
    if (mode == -1 || mode == 1) {
      if (memoriesFeed != null && stageContent != null) stageContent.removeView(memoriesFeed);
      if (feed == memoriesFeed) feed = null;
      memoriesFeed = null;
    }
    if (feed != null && (mode == -1 || feed.mode == mode)) {
      if (stageContent != null) stageContent.removeView(feed);
      feed = null;
    }
  }

  private boolean hasProfile() {
    return prefs().contains("person");
  }

  private boolean isAsnat() {
    return prefs().getString("person", "asnat").equals("asnat");
  }

  private String person() {
    return isAsnat() ? "Asnat" : "Youssef";
  }

  private String partner() {
    return isAsnat() ? "Youssef" : "Asnat";
  }

  private String heartSender() {
    return isAsnat() ? "asechka" : "me";
  }

  private void applyProfile() {
    speakerChoice = isAsnat() ? 1 : 0;
    recipientChoice = isAsnat() ? 1 : 0;
  }

  private void openStart() {
    choosingProfile = false;
    applyProfile();
    if (api.canOpen()) {
      appUnlocked = !biometrics.enabled();
      restoreSaved();
      showShell();
      refresh(true);
    } else showLogin();
  }

  private void chooseProfile(String id) {
    if (messages != null) messages.suspend();
    epoch++;
    refreshing = false;
    mutating = false;
    translationBusy = false;
    prefs()
        .edit()
        .putString("person", id)
        .putString("asnat-birthday", "08-05")
        .putString("youssef-birthday", "01-25")
        .apply();
    UniverseWidgets.updateAll(this);
    wordDraft = "";
    translations = null;
    sourceChoice = 0;
    toneChoice = 0;
    targetChoices = new boolean[] {true, true, true, true, true};
    applyProfile();
    openStart();
  }

  private void showIdentity() {
    if (games != null) { games.close(); games = null; }
    persistWords();
    hideKeyboard();
    choosingProfile = true;
    root = null;
    LinearLayout outer = u.column(), body = u.column();
    body.setGravity(Gravity.CENTER_VERTICAL);
    body.setPadding(u.dp(24), u.dp(32), u.dp(24), u.dp(32));
    u.add(body, u.label("OUR LITTLE UNIVERSE"), 0);
    u.add(body, u.title("Two people.\nOne little home.", 32), 14);
    u.add(
        body,
        u.text(
            "Who’s here today? Choose once, and we’ll remember the little details for you.",
            16,
            Ui.MUTED),
        14);
    ImageView art = u.image(body, "Our two cats under the stars", 180);
    art.setScaleType(ImageView.ScaleType.FIT_CENTER);
    art.setBackgroundColor(Color.TRANSPARENT);
    images.load("/assets/our-little-universe.png", art);
    profileCard(body, "asnat", "Asnat", "August 5", "A");
    profileCard(body, "youssef", "Youssef", "January 25", "Y");
    u.add(body, u.text("You can switch profiles in the app menu.", 12, Ui.MUTED), 20);
    outer.addView(u.scroll(body), new LinearLayout.LayoutParams(-1, 0, 1));
    mount(outer);
  }

  private void profileCard(
      LinearLayout parent, String id, String name, String birthday, String initial) {
    LinearLayout card = u.row(14);
    card.setPadding(u.dp(18), u.dp(18), u.dp(18), u.dp(18));
    android.graphics.drawable.GradientDrawable background = u.shape(Color.WHITE, 20);
    background.setStroke(u.dp(1), Ui.LINE);
    card.setBackground(
        new android.graphics.drawable.RippleDrawable(
            android.content.res.ColorStateList.valueOf(0x226b5cb5), background, null));
    TextView avatar = u.title(initial, 22);
    avatar.setGravity(Gravity.CENTER);
    avatar.setBackground(u.shape(id.equals("asnat") ? Ui.PALE : Ui.BLUE, 50));
    card.addView(avatar, new LinearLayout.LayoutParams(u.dp(52), u.dp(52)));
    LinearLayout copy = u.column();
    u.add(copy, u.title(name, 20), 0);
    u.add(copy, u.text("Birthday · " + birthday, 13, Ui.MUTED), 5);
    card.addView(copy, new LinearLayout.LayoutParams(0, -2, 1));
    card.addView(u.text("→", 24, Ui.PURPLE));
    card.setMinimumHeight(u.dp(88));
    card.setFocusable(true);
    card.setContentDescription("Choose " + name + ", birthday " + birthday);
    card.setOnClickListener(v -> chooseProfile(id));
    u.add(parent, card, 14);
  }

  private void showLogin() {
    if (games != null) { games.close(); games = null; }
    accessEpoch++;
    appUnlocked = false;
    if (entryGate != null) {
      entryGate.dismiss();
      entryGate = null;
    }
    if (activeDialog != null) {
      activeDialog.dismiss();
      activeDialog = null;
    }
    choosingProfile = false;
    root = null;
    LinearLayout outer = u.column();
    LinearLayout body = u.column();
    body.setPadding(u.dp(28), u.dp(40), u.dp(28), u.dp(32));
    body.setGravity(Gravity.CENTER_VERTICAL);
    Ui.Icon star = new Ui.Icon(this, 6, Ui.PURPLE);
    star.setBackground(u.shape(Ui.PALE, 24));
    star.setPadding(u.dp(16), u.dp(16), u.dp(16), u.dp(16));
    body.addView(star, new LinearLayout.LayoutParams(u.dp(62), u.dp(62)));
    u.add(body, u.label("OUR LITTLE UNIVERSE"), 28);
    u.add(body, u.title("Connect our\nlittle space.", 34), 12);
    u.add(
        body,
        u.text(
            "Connect once with our website code.\nWe’ll keep you signed in on this phone.",
            16,
            Ui.MUTED),
        12);
    LinearLayout card = u.card(body, android.graphics.Color.WHITE);
    u.add(card, u.label("OUR LITTLE CODE"), 0);
    EditText password = u.input("Enter our code", "", 160, false);
    password.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD);
    password.setImeOptions(android.view.inputmethod.EditorInfo.IME_ACTION_GO);
    if (Build.VERSION.SDK_INT >= 26) password.setAutofillHints(View.AUTOFILL_HINT_PASSWORD);
    u.add(card, password, 14);
    CheckBox show = new CheckBox(this);
    show.setText("Show code");
    show.setTextColor(Ui.MUTED);
    show.setOnCheckedChangeListener(
        (b, checked) -> {
          password.setTransformationMethod(
              checked ? null : android.text.method.PasswordTransformationMethod.getInstance());
          password.setSelection(password.length());
        });
    u.add(card, show, 4);
    TextView status = u.text("", 13, Ui.MUTED);
    status.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
    Button unlock = u.button("Open our little door  →", true, null);
    u.add(card, unlock, 12);
    u.add(card, status, 10);
    Runnable login =
        () -> {
          if (password.length() == 0) {
            status.setText("Enter our little code first.");
            return;
          }
          hideKeyboard();
          unlock.setEnabled(false);
          status.setText("Opening our little door…");
          String code = password.getText().toString();
          request(
              () -> api.login(code),
              data -> {
                password.setText("");
                appUnlocked = true;
                screen = 0;
                restoreSaved();
                showShell();
                SyncJob.schedule(this);
                toast("Welcome home, " + person() + " ♡");
                refresh(true);
              },
              error -> {
                unlock.setEnabled(true);
                status.setText(message(error));
              });
        };
    unlock.setOnClickListener(v -> login.run());
    password.setOnEditorActionListener(
        (v, id, event) -> {
          if (id == android.view.inputmethod.EditorInfo.IME_ACTION_GO) {
            login.run();
            return true;
          }
          return false;
        });
    u.add(body, u.text("С возвращением, Асечка ♡", 15, Ui.PURPLE), 26);
    u.add(body, u.text("Made with a whole lot of love. Only for you.", 12, Ui.MUTED), 8);
    ScrollView loginScroll = u.scroll(body);
    outer.addView(loginScroll, new LinearLayout.LayoutParams(-1, 0, 1));
    mount(outer);
  }

  private void showEntryGate() {
    if (entryGate != null || isFinishing() || isDestroyed()) return;
    LinearLayout body = u.column();
    body.setGravity(Gravity.CENTER);
    body.setPadding(u.dp(30), u.dp(30), u.dp(30), u.dp(30));
    body.setBackgroundColor(Ui.BG);
    TextView heart = u.title("♡", 44);
    heart.setGravity(Gravity.CENTER);
    u.add(body, heart, 0);
    TextView title = u.title("A little moment, just for us.", 25);
    title.setGravity(Gravity.CENTER);
    u.add(body, title, 20);
    u.add(body, u.button("Unlock with biometrics", true, this::unlockBiometricGate), 25);
    u.add(body, u.button("Use phone screen lock", false, this::confirmPhoneLock), 10);
    Dialog gate = new Dialog(this, android.R.style.Theme_Material_Light_NoActionBar);
    gate.setCancelable(false);
    gate.setCanceledOnTouchOutside(false);
    gate.setContentView(body);
    entryGate = gate;
    gate.show();
    gate.getWindow().setLayout(-1, -1);
    gate.setOnKeyListener(
        (d, key, event) -> {
          if (key == KeyEvent.KEYCODE_BACK) {
            if (event.getAction() == KeyEvent.ACTION_UP) moveTaskToBack(true);
            return true;
          }
          return false;
        });
  }

  private void openDoor() {
    appUnlocked = true;
    biometricBusy = false;
    if (entryGate != null) {
      entryGate.dismiss();
      entryGate = null;
    }
    refresh(false);
  }

  private void unlockBiometricGate() {
    if (biometricBusy || waitingForPhoneLock || !started || entryGate == null) return;
    biometricBusy = true;
    final long visit = accessEpoch;
    biometrics.authenticate(
        false,
        (success, message) -> {
          if (visit != accessEpoch || !started) return;
          biometricBusy = false;
          if (success) openDoor();
          else toast("Use your phone screen lock or try biometrics again.");
        });
  }

  private void confirmPhoneLock() {
    KeyguardManager manager = (KeyguardManager) getSystemService(KEYGUARD_SERVICE);
    Intent intent =
        manager.createConfirmDeviceCredentialIntent(
            "Our little universe", "Unlock Asechka with your phone’s screen lock.");
    if (intent == null) {
      toast("Set up a phone screen lock in Settings first.");
      return;
    }
    waitingForPhoneLock = true;
    startActivityForResult(intent, 481);
  }

  private void reconnect() {
    EditText code = u.input("Our website code", "", 160, false);
    code.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD);
    AlertDialog dialog =
        new AlertDialog.Builder(this)
            .setTitle("Reconnect our space")
            .setMessage(
                "Enter our website code to renew this phone’s connection. Your saved content stays"
                    + " here.")
            .setView(code)
            .setPositiveButton("Reconnect", null)
            .setNegativeButton("Cancel", null)
            .create();
    track(dialog);
    dialog.show();
    dialog
        .getButton(AlertDialog.BUTTON_POSITIVE)
        .setOnClickListener(
            v -> {
              String value = code.getText().toString();
              if (value.isEmpty()) {
                code.setError("Enter our website code.");
                return;
              }
              dialog.getButton(AlertDialog.BUTTON_POSITIVE).setEnabled(false);
              request(
                  () -> api.login(value),
                  result -> {
                    code.setText("");
                    dialog.dismiss();
                    api.retryNow();
                    refresh(true);
                  },
                  error -> {
                    dialog.getButton(AlertDialog.BUTTON_POSITIVE).setEnabled(true);
                    code.setError(message(error));
                  });
            });
  }

  private void showShell() {
    if (messages == null)
      messages = new Messages(this, api, () -> actor(), () -> started && appUnlocked && hasProfile() && !isFinishing() && !isDestroyed());
    root = u.column();
    root.setFocusableInTouchMode(true);
    root.setDescendantFocusability(android.view.ViewGroup.FOCUS_BEFORE_DESCENDANTS);
    LinearLayout toolbar = u.row(10);
    toolbar.setGravity(Gravity.CENTER_VERTICAL);
    toolbar.setPadding(u.dp(18), u.dp(8), u.dp(18), u.dp(8));
    LinearLayout brandStack = u.column();
    LinearLayout brandRow = u.row(7);
    brandRow.setGravity(Gravity.CENTER_VERTICAL);
    TextView brand = u.title("asechka.", 24);
    brandRow.addView(brand);
    sectionChip = u.text("", 11, 0xff6c5ce7);
    Compat.font(sectionChip, R.font.dm_sans, 700);
    sectionChip.setPadding(u.dp(9), u.dp(3), u.dp(9), u.dp(3));
    sectionChip.setBackground(u.shape(Ui.PALE, 100));
    sectionChip.setVisibility(View.GONE);
    brandRow.addView(sectionChip);
    brandStack.addView(brandRow);
    notice = u.text(connectionMessage, 11, Ui.MUTED);
    Compat.font(notice, R.font.dm_sans, 600);
    notice.setMaxLines(1);
    notice.setEllipsize(android.text.TextUtils.TruncateAt.END);
    notice.setPadding(u.dp(9), u.dp(3), u.dp(9), u.dp(3));
    notice.setBackground(u.shape(0xd8ffffff, 100, 0x226b5cb5));
    notice.setOnClickListener(
        v -> {
          if (api.store.pending() > 0 && !api.store.conflicts() && api.connected() && api.signedIn()) {
            api.retryNow();
            refresh(true);
          } else {
            connectionMenu();
          }
        });
    LinearLayout.LayoutParams noticeParams = new LinearLayout.LayoutParams(-2, -2);
    noticeParams.topMargin = u.dp(2);
    brandStack.addView(notice, noticeParams);
    toolbar.addView(brandStack, new LinearLayout.LayoutParams(0, -2, 1));

    LinearLayout actionPill = u.row(5);
    actionPill.setGravity(Gravity.CENTER_VERTICAL);
    actionPill.setPadding(u.dp(4), u.dp(4), u.dp(4), u.dp(4));
    android.graphics.drawable.GradientDrawable actionPillBg = u.shape(0xc8ffffff, 100);
    actionPillBg.setStroke(Math.max(1, u.dp(1)), 0x1f6b5cb5);
    actionPill.setBackground(actionPillBg);
    FrameLayout envelopeWrap = new FrameLayout(this);
    android.graphics.drawable.GradientDrawable circleBtnBg = u.shape(Color.WHITE, 100);
    circleBtnBg.setStroke(Math.max(1, u.dp(1)), 0x1a6b5cb5);
    envelopeWrap.setBackground(circleBtnBg);
    envelopeWrap.setForeground(new RippleDrawable(ColorStateList.valueOf(0x1f6c5ce7), null, u.shape(Color.WHITE, 100)));
    envelopeWrap.setContentDescription("Messages");
    envelopeWrap.setOnClickListener(v -> messages.open());
    envelopeWrap.addView(Glyph.view(this, "envelope", Ui.INK), new FrameLayout.LayoutParams(u.dp(18), u.dp(18), Gravity.CENTER));
    actionPill.addView(envelopeWrap, new LinearLayout.LayoutParams(u.dp(36), u.dp(36)));
    FrameLayout refreshWrap = new FrameLayout(this);
    android.graphics.drawable.GradientDrawable refreshBtnBg = u.shape(Color.WHITE, 100);
    refreshBtnBg.setStroke(Math.max(1, u.dp(1)), 0x1a6b5cb5);
    refreshWrap.setBackground(refreshBtnBg);
    refreshWrap.setForeground(new RippleDrawable(ColorStateList.valueOf(0x1f6c5ce7), null, u.shape(Color.WHITE, 100)));
    refreshWrap.setContentDescription("Refresh shared memories");
    ImageView refreshGlyph = Glyph.view(this, "refresh", Ui.INK);
    refreshWrap.addView(refreshGlyph, new FrameLayout.LayoutParams(u.dp(17), u.dp(17), Gravity.CENTER));
    refreshWrap.setOnClickListener(v -> {if(motion())refreshGlyph.animate().rotationBy(360).setDuration(650).setInterpolator(Motion.EASE).start();connectionMenu();});
    actionPill.addView(refreshWrap, new LinearLayout.LayoutParams(u.dp(36), u.dp(36)));
    TextView menu = SocialFeed.avatar(this, actor(), 36);
    menu.setForeground(new RippleDrawable(ColorStateList.valueOf(0x1f6c5ce7), null, u.shape(Color.WHITE, 100)));
    menu.setContentDescription("Settings and sign out");
    menu.setOnClickListener(v -> settings(menu));
    actionPill.addView(menu, new LinearLayout.LayoutParams(u.dp(36), u.dp(36)));
    toolbar.addView(actionPill);
    Motion.install(toolbar);
    root.addView(toolbar);

    content = u.column();
    content.setPadding(u.dp(22), u.dp(12), u.dp(22), u.dp(118));
    scroll = u.scroll(content);
    stage = new FrameLayout(this);
    stage.setClipChildren(false);
    stage.setClipToPadding(false);
    stageContent = new FrameLayout(this);
    stageContent.addView(scroll, new FrameLayout.LayoutParams(-1, -1));
    stage.addView(stageContent, new FrameLayout.LayoutParams(-1, -1));
    feed = homeFeed = memoriesFeed = null;

    navDock = u.row(10);
    navDock.setGravity(Gravity.CENTER_VERTICAL);
    navDock.setClipChildren(false);
    navDock.setClipToPadding(false);
    navDock.setPadding(u.dp(14), u.dp(4), u.dp(14), navBottomPad(navigationInset));

    FrameLayout navPillShell = new FrameLayout(this);
    navPillShell.setElevation(u.dp(8));
    if (Build.VERSION.SDK_INT >= 28) {
      navPillShell.setOutlineAmbientShadowColor(0x226b5cb5);
      navPillShell.setOutlineSpotShadowColor(0x2c6b5cb5);
    }
    android.graphics.drawable.GradientDrawable dockBg =
        new android.graphics.drawable.GradientDrawable(
            android.graphics.drawable.GradientDrawable.Orientation.TL_BR,
            new int[] {0xb8eeebf8, 0xb4e8effc});
    dockBg.setCornerRadius(u.dp(100));
    dockBg.setStroke(Math.max(1, u.dp(1.2f)), 0xb3ffffff);
    navPillShell.setBackground(dockBg);
    navPillShell.setClipToOutline(true);

    navPillView = new NavPillView(this);
    navActivePill = navPillView;
    navActivePill.setVisibility(View.INVISIBLE);
    navPillWidth = 0;
    navPillShell.addView(
        navActivePill, new FrameLayout.LayoutParams(-1, u.dp(46), Gravity.CENTER_VERTICAL | Gravity.START));

    bottom = u.row(3);
    bottom.setGravity(Gravity.CENTER_VERTICAL);
    bottom.setPadding(u.dp(7), u.dp(7), u.dp(7), u.dp(7));
    bottom.setBackground(null);
    buildNavTabs();
    navPillShell.addView(bottom, new FrameLayout.LayoutParams(-1, -1));
    navDock.addView(navPillShell, new LinearLayout.LayoutParams(0, u.dp(60), 1));

    FrameLayout createOrb = new FrameLayout(this);
    createOrb.setContentDescription("Create a post");
    createOrb.setElevation(u.dp(10));
    android.graphics.drawable.GradientDrawable orbBg =
        new android.graphics.drawable.GradientDrawable(
            android.graphics.drawable.GradientDrawable.Orientation.TL_BR,
            new int[] {0xff6c5ce7, 0xff6b5cb5});
    orbBg.setCornerRadius(u.dp(100));
    orbBg.setStroke(Math.max(1, u.dp(1.4f)), 0x80ffffff);
    createOrb.setBackground(
        new android.graphics.drawable.RippleDrawable(
            android.content.res.ColorStateList.valueOf(0x33ffffff), orbBg, null));
    createOrb.addView(Glyph.view(this, "plus", Color.WHITE), new FrameLayout.LayoutParams(u.dp(23), u.dp(23), Gravity.CENTER));
    createOrb.setOnClickListener(v -> choosePost());
    Motion.install(createOrb);
    navDock.addView(createOrb, new LinearLayout.LayoutParams(u.dp(60), u.dp(60)));

    FrameLayout.LayoutParams dockParams = new FrameLayout.LayoutParams(-1, -2, Gravity.BOTTOM);
    stage.addView(navDock, dockParams);
    root.addView(stage, new LinearLayout.LayoutParams(-1, 0, 1));
    scroll.setOnScrollChangeListener((v, x, y, oldX, oldY) -> Motion.reveal(content, scroll));
    mount(root);
    renderNav();
    render(false);
    root.requestFocus();
  }

  void gamesFocus(boolean focused,boolean pool) {
    if(root!=null&&root.getChildCount()>0)root.getChildAt(0).setVisibility(focused?View.GONE:View.VISIBLE);
    if(notice!=null)notice.setVisibility(focused?View.GONE:View.VISIBLE);
    if(navDock!=null)navDock.setVisibility(focused?View.GONE:View.VISIBLE);
    int orientation=pool?android.content.pm.ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE:android.content.pm.ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED;
    if(getRequestedOrientation()!=orientation)setRequestedOrientation(orientation);
  }

  private void settings(View anchor) {
    Ui.Sheet sheet = u.sheet("Our little settings", "");
    sheet.item("App updates", "Version " + updater.version() + " · check for a new release", "↻", false, updater::show);
    LinearLayout profile=u.row(14);profile.setPadding(u.dp(16),u.dp(14),u.dp(16),u.dp(14));profile.setBackground(u.shape(Color.WHITE,20,0x1a6b5cb5));profile.addView(SocialFeed.avatar(this,actor(),50),new LinearLayout.LayoutParams(u.dp(50),u.dp(50)));LinearLayout copy=u.column();copy.addView(u.title(person(),17));u.add(copy,u.text("Our little universe",14,Ui.MUTED),3);profile.addView(copy);u.add(sheet.items,profile,8);
    sheet.section("Feel a little more");
    sheet.toggle("Haptic feedback",prefs().getBoolean("haptics",true),on->prefs().edit().putBoolean("haptics",on).apply());
    sheet.toggle("Pause gentle animations",prefs().getBoolean("motion-paused",false),on->{prefs().edit().putBoolean("motion-paused",on).apply();render(true);});
    sheet.toggle("Partner heart & Love Jar alerts",prefs().getBoolean("alerts-enabled",false),on->{
      prefs().edit().putBoolean("alerts-enabled",on).apply();
      if(on&&Build.VERSION.SDK_INT>=33&&checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS)!=android.content.pm.PackageManager.PERMISSION_GRANTED){
        requestPermissions(new String[]{android.Manifest.permission.POST_NOTIFICATIONS},4091);
      }
    });
    sheet.section("Our little door");
    if (biometrics.available() || biometrics.enabled())
      sheet.item(
          biometrics.enabled() ? "Turn off biometric unlock" : "Enable biometric unlock",
          "Optional · fingerprint, face unlock or your phone screen lock",
          "♡",
          false,
          () -> {
            if (biometrics.enabled()) {
              biometrics.disable();
              toast("Biometric unlock turned off.");
            } else
              biometrics.authenticate(
                  true,
                  (success, message) -> toast(success ? "Biometric unlock is ready. ♡" : message));
          });
    sheet.item(
        "Refresh & reconnect",
        "Refresh now, retry saves, or enter our code again",
        "↻",
        false,
        this::connectionMenu);
    sheet.item(
        "Saved changes · " + api.store.pending(),
        "See what’s waiting to sync",
        "↻",
        false,
        this::showOutbox);
    if (!api.signedIn())
      sheet.item(
          "Reconnect with our code", "Bring both phones up to date", "↗", false, this::reconnect);
    sheet.item("Switch profile · " + person(), "Asnat or Youssef", "♡", false, this::showIdentity);
    sheet.item(
        "Our birthdays",
        "Asnat · August 5   /   Youssef · January 25",
        "✦",
        false,
        () ->
            new AlertDialog.Builder(this)
                .setTitle("Two favorite days")
                .setMessage(
                    "Asnat · August 5\n"
                        + "Youssef · January 25\n\n"
                        + "Remembered every year, even offline.")
                .setPositiveButton("Lovely ♡", null)
                .show());
    sheet.item(
        "Lock our little door",
        "Open it again with our code",
        "⌑",
        true,
        () ->
            new AlertDialog.Builder(this)
                .setTitle("Lock our little door?")
                .setMessage("Your saved content stays safely on this phone.")
                .setNegativeButton("Keep it open", null)
                .setPositiveButton("Lock", (d, w) -> signOut())
                .show());
    track(sheet);
    sheet.show();
  }

  private String lastSyncedLabel() {
    if (lastSyncedAt <= 0) return "Not synced yet";
    long sec = Math.max(0, (System.currentTimeMillis() - lastSyncedAt) / 1000L);
    if (sec < 15) return "Synced just now";
    if (sec < 60) return "Synced " + sec + "s ago";
    long min = sec / 60;
    if (min < 60) return "Synced " + min + "m ago";
    long hr = min / 60;
    if (hr < 24) return "Synced " + hr + "h ago";
    return "Synced " + (hr / 24) + "d ago";
  }

  private void connectionMenu() {
    Ui.Sheet sheet = u.sheet("Our connection", connectionMessage + "\n" + lastSyncedLabel());
    sheet.item(
        "Refresh now",
        "Get the latest photos, quotes, hearts and shared days",
        "↻",
        false,
        () -> {
          api.retryNow();
          refresh(true);
        });
    sheet.item(
        "Reconnect & retry",
        "Enter our code again and retry saved hearts automatically",
        "♡",
        false,
        this::reconnect);
    sheet.item(
        "Saved changes", "See anything still waiting on this phone", "↓", false, this::showOutbox);
    track(sheet);
    sheet.show();
  }

  private android.content.SharedPreferences prefs() {
    return getSharedPreferences("preferences", MODE_PRIVATE);
  }

  private boolean motion() {
    return Motion.enabled(this);
  }

  private void signOut() {
    epoch++;
    api.clearSession();
    api.store.lock();
    UniverseWidgets.updateAll(this);
    SyncJob.cancel(this);
    images.clear();
    memories = music = together = daily = translations = null;
    wordDraft = "";
    translationBusy = false;
    translatorReady = false;
    mutating = false;
    refreshing = false;
    pending = 0;
    showLogin();
  }

  private void select(int target) {
    hideKeyboard();
    if (screen == target) {
      if (feed != null && feed.getVisibility() == View.VISIBLE) feed.smoothScrollToPosition(0);
      else scroll.smoothScrollTo(0, 0);
      return;
    }
    int previous = screen;
    if (previous == 6 && target != 6 && games != null) games.suspend();
    screen = target;
    root.requestFocus();
    renderNav();
    render(false);
    if (stageContent != null) Motion.enter(stageContent, Integer.compare(navPosition(target), navPosition(previous)));
    scroll.scrollTo(0, 0);
    scroll.clearFocus();
    root.requestFocus();
    if (target == 4) checkTranslator();
  }

  private int navPosition(int target) {
    int normalized = (target == 2 || target == 5) ? 1 : target;
    int[] order = {0, 1, 3, 4, 6};
    for (int i = 0; i < order.length; i++) if (order[i] == normalized) return i;
    return 0;
  }

  private boolean compact() {
    return getResources().getConfiguration().screenHeightDp < 420;
  }

  private int navBottomPad(int inset) {
    if (inset >= u.dp(36)) return inset + u.dp(6);
    return inset > 0 ? u.dp(19) : u.dp(10);
  }

  private final class NavPillView extends View {
    private final Paint fillPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint strokePaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final RectF rect = new RectF();
    private final float strokeW;
    private float pillX, pillW;
    private ValueAnimator animator;

    NavPillView(Context context) {
      super(context);
      strokeW = Math.max(1f, u.dp(1));
      fillPaint.setColor(0xebffffff);
      fillPaint.setStyle(Paint.Style.FILL);
      strokePaint.setColor(0x286b5cb5);
      strokePaint.setStyle(Paint.Style.STROKE);
      strokePaint.setStrokeWidth(strokeW);
    }

    void slideTo(float targetX, float targetW, boolean animate) {
      if (animator != null) {
        animator.cancel();
        animator = null;
      }
      if (targetW <= 0f) return;
      setVisibility(View.VISIBLE);
      if (!animate || pillW <= 0f || (Math.abs(targetX - pillX) < 0.5f && Math.abs(targetW - pillW) < 0.5f)) {
        pillX = targetX;
        pillW = targetW;
        invalidate();
        return;
      }
      final float startX = pillX;
      final float startW = pillW;
      animator = ValueAnimator.ofFloat(0f, 1f);
      animator.setDuration(260);
      animator.setInterpolator(Motion.SPRING_OUT);
      animator.addUpdateListener(
          a -> {
            float t = (float) a.getAnimatedValue();
            pillX = startX + (targetX - startX) * t;
            pillW = startW + (targetW - startW) * t;
            invalidate();
          });
      animator.start();
    }

    @Override
    protected void onDetachedFromWindow() {
      if (animator != null) {
        animator.cancel();
        animator = null;
      }
      super.onDetachedFromWindow();
    }

    @Override
    protected void onDraw(Canvas canvas) {
      if (pillW <= 0f || getHeight() <= 0) return;
      float half = strokeW * 0.5f;
      float h = getHeight() - strokeW;
      if (h <= 0f) return;
      float radius = h * 0.5f;
      rect.set(pillX + half, half, pillX + pillW - half, getHeight() - half);
      canvas.drawRoundRect(rect, radius, radius, fillPaint);
      canvas.drawRoundRect(rect, radius, radius, strokePaint);
    }
  }

  private void buildNavTabs() {
    int[] order = {0, 1, 3, 4, 6};
    String[] tabSymbols = {"home", "photos", "music", "days", "words", "quote", "games"};
    int activeViolet = 0xff6c5ce7;
    navTabs = new LinearLayout[order.length];
    navIcons = new ImageView[order.length];
    navLabels = new TextView[order.length];
    navActiveGlyphs = new Glyph[order.length];
    navInactiveGlyphs = new Glyph[order.length];
    bottom.removeAllViews();
    for (int p = 0; p < order.length; p++) {
      final int i = order[p];
      final int target = i;
      LinearLayout tab = u.row(6);
      tab.setGravity(Gravity.CENTER);
      tab.setContentDescription(labels[i]);
      tab.setFocusable(true);
      tab.setBackground(
          new android.graphics.drawable.RippleDrawable(
              android.content.res.ColorStateList.valueOf(0x1f6c5ce7),
              null,
              u.shape(Color.WHITE, 100)));
      navActiveGlyphs[p] = new Glyph(tabSymbols[i], activeViolet);
      navInactiveGlyphs[p] = new Glyph(tabSymbols[i], Ui.INK);
      ImageView icon = new ImageView(this);
      icon.setImageDrawable(navInactiveGlyphs[p]);
      tab.addView(icon, new LinearLayout.LayoutParams(u.dp(20), u.dp(20)));
      TextView label = u.text(labels[i], 13, activeViolet);
      label.setMaxLines(1);
      label.setSingleLine(true);
      Compat.font(label, R.font.dm_sans, 700);
      label.setVisibility(View.GONE);
      tab.addView(label, new LinearLayout.LayoutParams(-2, -2));
      tab.setOnClickListener(v -> select(target));
      tab.setOnTouchListener(
          (v, e) -> {
            int action = e.getActionMasked();
            if (action == MotionEvent.ACTION_DOWN) {
              if (motion())
                v.animate().scaleX(0.93f).scaleY(0.93f).setDuration(90).setInterpolator(Motion.EASE).start();
            } else if (action == MotionEvent.ACTION_UP || action == MotionEvent.ACTION_CANCEL) {
              if (action == MotionEvent.ACTION_UP
                  && e.getX() >= 0
                  && e.getX() < v.getWidth()
                  && e.getY() >= 0
                  && e.getY() < v.getHeight()) Motion.haptic(v, false);
              v.animate()
                  .scaleX(1f)
                  .scaleY(1f)
                  .setDuration(motion() ? 240 : 0)
                  .setInterpolator(Motion.OVERSHOOT)
                  .start();
            }
            return false;
          });
      Motion.customTouch(tab);
      navTabs[p] = tab;
      navIcons[p] = icon;
      navLabels[p] = label;
      bottom.addView(tab, new LinearLayout.LayoutParams(0, u.dp(46), 1));
    }
  }

  private void renderNav() {
    if (navTabs == null) buildNavTabs();
    int[] order = {0, 1, 3, 4, 6};
    int activePosition = 0;
    for (int position = 0; position < order.length; position++) {
      int i = order[position];
      if (screen == i || (i == 1 && (screen == 2 || screen == 5))) {
        activePosition = position;
        break;
      }
    }
    if (sectionChip != null) {
      int normalized = (screen == 2 || screen == 5) ? 1 : screen;
      if (normalized == 0) {
        if (sectionChip.getVisibility() == View.VISIBLE) {
          if (motion()) {
            sectionChip.animate().cancel();
            sectionChip
                .animate()
                .alpha(0f)
                .scaleX(0.9f)
                .scaleY(0.9f)
                .setDuration(140)
                .setInterpolator(Motion.EASE)
                .withEndAction(
                    () -> {
                      sectionChip.setVisibility(View.GONE);
                      sectionChip.setAlpha(1f);
                      sectionChip.setScaleX(1f);
                      sectionChip.setScaleY(1f);
                    })
                .start();
          } else {
            sectionChip.setVisibility(View.GONE);
          }
        }
      } else {
        boolean wasHidden = sectionChip.getVisibility() != View.VISIBLE;
        sectionChip.animate().cancel();
        sectionChip.setText(labels[normalized]);
        sectionChip.setVisibility(View.VISIBLE);
        if ((wasHidden || activePosition != lastNavIndex) && motion()) {
          sectionChip.setAlpha(0f);
          sectionChip.setScaleX(0.9f);
          sectionChip.setScaleY(0.9f);
          sectionChip
              .animate()
              .alpha(1f)
              .scaleX(1f)
              .scaleY(1f)
              .setDuration(180)
              .setInterpolator(Motion.EASE)
              .start();
        } else {
          sectionChip.setAlpha(1f);
          sectionChip.setScaleX(1f);
          sectionChip.setScaleY(1f);
        }
      }
    }
    final boolean hadPill = navPillView != null && navPillView.getVisibility() == View.VISIBLE && navPillWidth > 0;
    final int direction = Integer.compare(activePosition, lastNavIndex);
    if (navPreDrawListener != null) {
      bottom.getViewTreeObserver().removeOnPreDrawListener(navPreDrawListener);
      navPreDrawListener = null;
    }
    final int activeIdx = activePosition;
    if (navPillView != null) {
      navPreDrawListener =
          new ViewTreeObserver.OnPreDrawListener() {
            public boolean onPreDraw() {
              bottom.getViewTreeObserver().removeOnPreDrawListener(this);
              if (navPreDrawListener == this) navPreDrawListener = null;
              View targetTab = navTabs[activeIdx];
              int targetW = targetTab.getWidth();
              float targetX = targetTab.getLeft();
              if (targetW <= 0) return true;
              navPillWidth = targetW;
              navPillView.slideTo(targetX, targetW, hadPill && motion());
              return true;
            }
          };
      bottom.getViewTreeObserver().addOnPreDrawListener(navPreDrawListener);
    }
    if (bottom.isLaidOut() && hadPill && motion()) {
      ChangeBounds cb = new ChangeBounds();
      cb.setDuration(240);
      cb.setInterpolator(Motion.SPRING_OUT);
      TransitionManager.beginDelayedTransition(bottom, cb);
    }
    for (int position = 0; position < order.length; position++) {
      int i = order[position];
      boolean selected = screen == i || (i == 1 && (screen == 2 || screen == 5));
      LinearLayout tab = navTabs[position];
      boolean wasSelected = tab.isSelected();
      tab.setSelected(selected);
      tab.setPadding(selected ? u.dp(15) : 0, 0, selected ? u.dp(15) : 0, 0);
      ImageView icon = navIcons[position];
      icon.setImageDrawable(selected ? navActiveGlyphs[position] : navInactiveGlyphs[position]);
      if (selected && !wasSelected && motion()) {
        icon.animate().cancel();
        icon.setScaleX(0.86f);
        icon.setScaleY(0.86f);
        icon.setAlpha(0.75f);
        icon.animate()
            .scaleX(1.06f)
            .scaleY(1.06f)
            .alpha(1f)
            .setDuration(140)
            .setInterpolator(Motion.EASE)
            .withEndAction(
                () ->
                    icon.animate()
                        .scaleX(1f)
                        .scaleY(1f)
                        .setDuration(140)
                        .setInterpolator(Motion.EASE)
                        .start())
            .start();
      } else if (!selected && wasSelected && motion()) {
        icon.animate().cancel();
        icon.animate()
            .scaleX(1f)
            .scaleY(1f)
            .alpha(0.64f)
            .setDuration(160)
            .setInterpolator(Motion.EASE)
            .start();
      } else {
        icon.animate().cancel();
        icon.setAlpha(selected ? 1f : 0.64f);
        icon.setScaleX(1f);
        icon.setScaleY(1f);
      }
      TextView label = navLabels[position];
      if (selected) {
        boolean wasVisible = label.getVisibility() == View.VISIBLE;
        label.animate().cancel();
        label.setVisibility(View.VISIBLE);
        if (!wasVisible && motion() && hadPill) {
          label.setAlpha(0f);
          label.setTranslationX((direction >= 0 ? 1 : -1) * u.dp(5));
          label.animate()
              .alpha(1f)
              .translationX(0f)
              .setStartDelay(55)
              .setDuration(185)
              .setInterpolator(Motion.EASE)
              .start();
        } else {
          label.setAlpha(1f);
          label.setTranslationX(0f);
        }
      } else {
        label.animate().cancel();
        label.setAlpha(1f);
        label.setTranslationX(0f);
        label.setVisibility(View.GONE);
      }
      LinearLayout.LayoutParams lp = (LinearLayout.LayoutParams) tab.getLayoutParams();
      int wantWidth = selected ? -2 : 0;
      float wantWeight = selected ? 0f : 1f;
      if (lp.width != wantWidth || lp.weight != wantWeight) {
        lp.width = wantWidth;
        lp.weight = wantWeight;
        tab.setLayoutParams(lp);
      }
    }
    lastNavIndex = activePosition;
    if (navDock != null) navDock.bringToFront();
  }

  private void render(boolean keepScroll) {
    if (content == null) return;
    if (games != null) games.setVisibility(screen == 6 ? View.VISIBLE : View.GONE);
    if (screen == 6) {
      scroll.setVisibility(View.GONE);
      if (homeFeed != null) homeFeed.setVisibility(View.GONE);
      if (memoriesFeed != null) memoriesFeed.setVisibility(View.GONE);
      if (feed != null) feed.setVisibility(View.GONE);
      if (games == null) games = new GamesView(this, api);
      if (games.getParent() != stageContent) {
        if (games.getParent() instanceof ViewGroup) ((ViewGroup) games.getParent()).removeView(games);
        stageContent.addView(games, 0, new FrameLayout.LayoutParams(-1, -1));
      }
      if (navDock != null) navDock.bringToFront();
      games.setVisibility(View.VISIBLE);
      if (!gameInvite.isEmpty()) { games.invitation(gameInvite); gameInvite = ""; }
      if (appUnlocked && started) games.activate();
      return;
    }
    if (screen == 0 || screen == 1 || screen == 5) {
      scroll.setVisibility(View.GONE);
      SocialFeed targetFeed = screen == 0 ? homeFeed : (screen == 1 ? memoriesFeed : (feed != null && feed.mode == 5 ? feed : null));
      boolean freshFeed = targetFeed == null;
      if (freshFeed) {
        if (screen == 5 && feed != null && feed != homeFeed && feed != memoriesFeed) stageContent.removeView(feed);
        if (screen != 0) quoteText = quoteCounter = null;
        targetFeed = new SocialFeed(this, this, screen, feedHeader());
        stageContent.addView(targetFeed, 0, new FrameLayout.LayoutParams(-1, -1));
        if (screen == 0) homeFeed = targetFeed;
        else if (screen == 1) memoriesFeed = targetFeed;
      }
      if (homeFeed != null && homeFeed != targetFeed) homeFeed.setVisibility(View.GONE);
      if (memoriesFeed != null && memoriesFeed != targetFeed) memoriesFeed.setVisibility(View.GONE);
      if (feed != null && feed != targetFeed) feed.setVisibility(View.GONE);
      feed = targetFeed;
      if (navDock != null) navDock.bringToFront();
      feed.setVisibility(View.VISIBLE);
      feed.savedOnly(savedPosts);
      feed.photoSection(photoSection);
      feed.memoryFilter(screen == 1 ? memoryFilter : 0);
      feed.searchQuery(screen == 1 ? memorySearch : "");
      feed.submit(memories, keepScroll || !freshFeed);
      return;
    }
    if (homeFeed != null) homeFeed.setVisibility(View.GONE);
    if (memoriesFeed != null) memoriesFeed.setVisibility(View.GONE);
    if (feed != null) feed.setVisibility(View.GONE);
    scroll.setVisibility(View.VISIBLE);
    int y = keepScroll ? scroll.getScrollY() : 0;
    content.removeAllViews();
    quoteText = quoteCounter = timer = null;
    if (screen == 0) home();
    if (screen == 1 || screen == 5) memories();
    if (screen == 2) music();
    if (screen == 3) days();
    if (screen == 4) words();
    Motion.install(content);
    content
        .getViewTreeObserver()
        .addOnPreDrawListener(
            new android.view.ViewTreeObserver.OnPreDrawListener() {
              public boolean onPreDraw() {
                content.getViewTreeObserver().removeOnPreDrawListener(this);
                if (keepScroll) scroll.scrollTo(0, y);
                Motion.reveal(content, scroll);
                return true;
              }
            });
  }

  private View feedHeader() {
    boolean home = screen == 0 && !savedPosts;
    LinearLayout header = u.column();
    header.setPadding(0, u.dp(10), 0, u.dp(12));
    header.setClipChildren(false);
    header.setClipToPadding(false);
    HorizontalScrollView stories = new HorizontalScrollView(this);
    stories.setHorizontalScrollBarEnabled(false);
    stories.setClipChildren(false);
    stories.setClipToPadding(false);
    LinearLayout row = u.row(6);
    int rowPadH = u.dp(home ? 16 : 14);
    row.setPadding(rowPadH, u.dp(home ? 0 : 4), rowPadH, u.dp(home ? 8 : 10));
    String[] titles = {"Create", "Our corner", "Our days", savedPosts ? "All posts" : "Saved"};
    String[] symbols = {"plus", "heart", "sparkles", "bookmark"};
    for(int i=0;i<titles.length;i++){
      if(home && i==2)continue;
      final int action=i;
      LinearLayout story=u.column();story.setGravity(Gravity.CENTER);
      boolean activeSaved = i == 3 && savedPosts;
      LinearLayout pill=u.row(5);pill.setGravity(Gravity.CENTER);pill.setPadding(u.dp(6),0,u.dp(6),0);
      pill.setBackground(u.shape(activeSaved ? Ui.PRIMARY : Color.WHITE, 100, activeSaved ? Ui.PRIMARY : 0x226b5cb5));
      pill.addView(Glyph.view(this,symbols[i],activeSaved ? Color.WHITE : Ui.PURPLE),new LinearLayout.LayoutParams(u.dp(14),u.dp(14)));
      TextView name=u.text(titles[i],12,activeSaved ? Color.WHITE : Ui.INK);Compat.font(name,R.font.dm_sans,600);name.setSingleLine(true);pill.addView(name);
      story.addView(pill,new LinearLayout.LayoutParams(-1,u.dp(40)));
      story.setContentDescription(titles[i]);
      story.setOnClickListener(v->{if(action==0)choosePost();if(action==1)ourCorner();if(action==2)select(3);if(action==3){savedPosts=!savedPosts;clearFeedCache(-1);render(false);}});
      float weight = home ? 1f : (i == 1 ? 1.24f : i == 2 ? 1.04f : (i == 3 && savedPosts ? 1.02f : 0.86f));
      row.addView(story,new LinearLayout.LayoutParams(0,-2,weight));
    }
    header.addView(row);
    LinearLayout intro = u.column();
    intro.setPadding(u.dp(22), u.dp(7), u.dp(22), u.dp(16));
    u.add(
        intro,
        u.label(
            savedPosts
                ? "SAVED FOR US"
                : screen == 1
                    ? (memoryFilter == 2
                        ? "WORDS WORTH KEEPING"
                        : memoryFilter == 1 && photoSection.equals("photography")
                            ? "EVERYDAY FRAMES"
                            : "OUR SHARED TIMELINE")
                    : screen == 5 ? "WORDS WORTH KEEPING" : "OUR LITTLE UNIVERSE"),
        0);
    u.add(
        intro,
        u.title(
            savedPosts
                ? "Kept close."
                : screen == 1
                    ? (memoryFilter == 2
                        ? "Words to keep."
                        : memoryFilter == 1 && photoSection.equals("photography")
                            ? "Photography."
                            : "Our memories.")
                    : screen == 5 ? "Words to keep." : "Our little us.",
            28),
        6);
    u.add(
        intro,
        u.text(
            savedPosts
                ? "Your saved photos and words, in one place."
                : screen == 1
                    ? "Photos, quotes, and our soundtrack — all in one place."
                    : "A little life together, one moment at a time.",
            15,
            Ui.MUTED),
        4);
    if (screen == 5 && !savedPosts) {
      u.add(intro, memoriesSwitcher(2), 14);
    }
    if (screen == 1) {
      u.add(intro, memoriesSwitcher(memoryFilter), 14);
      if (memoryFilter == 1) {
        LinearLayout sections = u.row(3);sections.setBackground(u.shape(Ui.PALE,100,0x186b5cb5));sections.setPadding(u.dp(3),u.dp(3),u.dp(3),u.dp(3));
        String[] values = {"all", "memories", "photography"};
        String[] names = {"All", "Memories", "Photography"};
        final Button[] sectionButtons = new Button[values.length];
        for (int i = 0; i < values.length; i++) {
          final String section = values[i];
          boolean activeSec = section.equals(photoSection);
          Button choice = u.textButton(names[i], () -> {
            photoSection = section;
            for (int j = 0; j < values.length; j++) {
              boolean activeJ = values[j].equals(photoSection);
              sectionButtons[j].setTextColor(activeJ ? 0xff6c5ce7 : Ui.MUTED);
              Compat.font(sectionButtons[j], R.font.dm_sans, activeJ ? 700 : 600);
              sectionButtons[j].setBackground(
                  u.shape(activeJ ? Color.WHITE : Color.TRANSPARENT, 100, activeJ ? 0x186b5cb5 : 0));
              sectionButtons[j].setSelected(activeJ);
            }
            TextView headingLabel = (TextView) intro.getChildAt(0);
            TextView headingTitle = (TextView) intro.getChildAt(1);
            headingLabel.setText(
                photoSection.equals("photography") ? "EVERYDAY FRAMES" : "OUR SHARED TIMELINE");
            headingTitle.setText(
                photoSection.equals("photography") ? "Photography." : "Our memories.");
            if (feed != null) {
              feed.photoSection(photoSection);
              feed.submit(memories, false);
            }
          });
          choice.setTextSize(12);choice.setTextColor(activeSec?0xff6c5ce7:Ui.MUTED);Compat.font(choice,R.font.dm_sans,activeSec?700:600);choice.setMinHeight(u.dp(32));choice.setMinimumHeight(u.dp(32));choice.setPadding(u.dp(6),0,u.dp(6),0);choice.setBackground(u.shape(activeSec?Color.WHITE:Color.TRANSPARENT,100,activeSec?0x186b5cb5:0));
          choice.setContentDescription("Photo collection: " + names[i]);
          choice.setSelected(activeSec);
          sectionButtons[i] = choice;
          sections.addView(choice, new LinearLayout.LayoutParams(0, u.dp(32), 1));
        }
        u.add(intro, sections, 8);
      }
      LinearLayout searchWrap = u.row(8);
      searchWrap.setGravity(Gravity.CENTER_VERTICAL);
      searchWrap.setPadding(u.dp(12), u.dp(2), u.dp(10), u.dp(2));
      searchWrap.setBackground(u.shape(Color.WHITE, 16, 0x1c6b5cb5));
      searchWrap.addView(Glyph.view(this, "search", Ui.MUTED), new LinearLayout.LayoutParams(u.dp(16), u.dp(16)));
      EditText search = u.input("Search quotes, captions, dates…", memorySearch, 120, false);
      search.setSingleLine(true);
      search.setBackgroundColor(Color.TRANSPARENT);
      search.setPadding(0, u.dp(10), 0, u.dp(10));
      searchWrap.addView(search, new LinearLayout.LayoutParams(0, -2, 1));
      ImageView clearSearch = Glyph.view(this, "close", Ui.MUTED);
      clearSearch.setContentDescription("Clear search");
      clearSearch.setPadding(u.dp(4), u.dp(4), u.dp(4), u.dp(4));
      clearSearch.setVisibility(memorySearch.isEmpty() ? View.GONE : View.VISIBLE);
      clearSearch.setOnClickListener(v -> search.setText(""));
      searchWrap.addView(clearSearch, new LinearLayout.LayoutParams(u.dp(24), u.dp(24)));
      search.addTextChangedListener(new android.text.TextWatcher() {
        public void beforeTextChanged(CharSequence s, int start, int count, int after) {}
        public void onTextChanged(CharSequence s, int start, int before, int count) {}
        public void afterTextChanged(android.text.Editable s) {
          memorySearch = s == null ? "" : s.toString();
          clearSearch.setVisibility(memorySearch.isEmpty() ? View.GONE : View.VISIBLE);
          if (feed != null) {
            feed.searchQuery(memorySearch);
            feed.submit(memories, false);
          }
        }
      });
      u.add(intro, searchWrap, 10);
    }
    LinearLayout compose = u.row(12);
    compose.setPadding(u.dp(14), u.dp(12), u.dp(14), u.dp(12));
    compose.setBackground(u.shape(Color.WHITE, 22, 0x1f6b5cb5));
    compose.addView(
        SocialFeed.avatar(this, actor(), 38), new LinearLayout.LayoutParams(u.dp(38), u.dp(38)));
    compose.addView(
        u.text("Something to share, " + person() + "?", 14, Ui.MUTED),
        new LinearLayout.LayoutParams(0, -2, 1));
    compose.addView(
        new SocialFeed.Icon(this, "plus"), new LinearLayout.LayoutParams(u.dp(34), u.dp(34)));
    compose.setOnClickListener(v -> { if (screen == 1 && photoSection.equals("photography")) createPost(true); else choosePost(); });
    u.add(intro, compose, 17);
    if (!home) header.addView(intro);
    if ((screen == 5 || (screen == 1 && memoryFilter == 2)) && !savedPosts) {
      LinearLayout carousel = u.column();
      carousel.setPadding(u.dp(18), 0, u.dp(18), u.dp(14));
      quoteCarousel(carousel);
      header.addView(carousel);
    }
    if (screen == 0 && !savedPosts) {
      if (homeExtras != null) homeExtras.close();
      homeExtras =
          new HomeExtras(
              this,
              api,
              destination -> {
                if (destination <= 2) book.show(true, destination);
                else book.show(false, 0);
              },
              flushHearts);
      header.addView(homeExtras.view(), 1);
    }
    Motion.install(header);
    return header;
  }

  private LinearLayout createTile(String symbol, int iconTint, int cardBg, String badge, String title, String subtitle, Runnable action) {
    LinearLayout card = u.column();
    card.setPadding(u.dp(14), u.dp(14), u.dp(14), u.dp(14));
    card.setBackground(u.shape(cardBg, 22, 0x1e6b5cb5));
    card.setMinimumHeight(u.dp(122));
    LinearLayout topRow = u.row(6);
    topRow.setGravity(Gravity.CENTER_VERTICAL);
    FrameLayout iconCircle = new FrameLayout(this);
    iconCircle.setBackground(u.shape(Color.WHITE, 100, 0x186b5cb5));
    iconCircle.addView(Glyph.view(this, symbol, iconTint), new FrameLayout.LayoutParams(u.dp(18), u.dp(18), Gravity.CENTER));
    topRow.addView(iconCircle, new LinearLayout.LayoutParams(u.dp(36), u.dp(36)));
    topRow.addView(new View(this), new LinearLayout.LayoutParams(0, 1, 1));
    topRow.addView(Glyph.view(this, "arrow.up.right", 0x806b5cb5), new LinearLayout.LayoutParams(u.dp(14), u.dp(14)));
    card.addView(topRow);
    TextView k = u.label(badge);
    k.setTextSize(9);
    u.add(card, k, 10);
    TextView t = u.title(title, 15);
    u.add(card, t, 3);
    TextView s = u.text(subtitle, 12, Ui.MUTED);
    s.setMaxLines(2);
    u.add(card, s, 3);
    card.setContentDescription(title + ". " + subtitle);
    card.setOnClickListener(v -> action.run());
    Motion.install(card);
    return card;
  }

  private void choosePost() {
    Ui.Sheet sheet = u.sheet("Share a little something", "Pick what you want to add to our universe.");
    String partnerName = actor().equals("asnat") ? "Youssef" : "Asnat";
    LinearLayout row1 = u.row(10);
    row1.addView(
        createTile("photos", 0xff6c5ce7, Ui.PALE, "PHOTO", "Photo", "A moment from our day", () -> { sheet.dismiss(); createPost(true); }),
        new LinearLayout.LayoutParams(0, -1, 1));
    row1.addView(
        createTile("quote", Ui.PURPLE, Ui.BLUE, "QUOTE", "Quote", "Words worth keeping", () -> { sheet.dismiss(); createPost(false); }),
        new LinearLayout.LayoutParams(0, -1, 1));
    u.add(sheet.items, row1, 4);

    LinearLayout row2 = u.row(10);
    row2.addView(
        createTile("envelope", 0xffc04c7a, 0xfff8eef6, "LOVE JAR", "Note for " + partnerName, "Keep or read-once note", () -> { sheet.dismiss(); messages.compose(); }),
        new LinearLayout.LayoutParams(0, -1, 1));
    row2.addView(
        createTile("camera", Ui.INK, Color.WHITE, "GALLERY", "Photography", "Everyday frames we spot", () -> {
          sheet.dismiss();
          memoryEditor = new MemoryEditor(true, null, "photography");
          memoryEditor.show();
        }),
        new LinearLayout.LayoutParams(0, -1, 1));
    u.add(sheet.items, row2, 10);
    track(sheet);
    sheet.show();
  }

  private void ourCorner() {
    LinearLayout previous = content;
    content = u.column();
    content.setPadding(u.dp(20), u.dp(12), u.dp(20), u.dp(28));
    home();
    LinearLayout body = content;
    content = previous;
    Dialog dialog = u.fullScreenDialog();
    LinearLayout outer = u.column();
    outer.setBackgroundColor(Ui.BG);
    u.applyWindowInsets(outer, 0, 8, 0, 0);
    LinearLayout bar = u.row(8);
    bar.setPadding(u.dp(20), u.dp(10), u.dp(20), u.dp(10));
    LinearLayout titleCol = u.column();
    titleCol.addView(u.label("KEEPSAKES & NOTES"));
    u.add(titleCol, u.title("Our corner", 20), 2);
    bar.addView(titleCol, new LinearLayout.LayoutParams(0, -2, 1));
    bar.addView(u.pillButton("Done", false, dialog::dismiss));
    outer.addView(bar);
    outer.addView(u.scroll(body), new LinearLayout.LayoutParams(-1, 0, 1));
    dialog.setContentView(outer);
    track(dialog);
    dialog.show();
    outer.requestApplyInsets();
    body.setBackgroundColor(Ui.BG);
    dialog.getWindow().setLayout(-1, -1);
  }

  public String actor() {
    return person().equals("Asnat") ? "asnat" : "youssef";
  }

  private void readGameInvitation(Intent intent) {
    Uri uri = intent == null ? null : intent.getData();
    if (uri == null || !"asechka".equals(uri.getScheme()) || !"games".equals(uri.getHost())) return;
    String code = uri.getQueryParameter("code");
    if (code != null && code.matches("[A-Za-z0-9]{6}")) {
      gameInvite = code.toUpperCase(Locale.US);
      screen = 6;
    }
  }

  @Override
  protected void onNewIntent(Intent intent) {
    super.onNewIntent(intent);
    setIntent(intent);
    readGameInvitation(intent);
    if (!gameInvite.isEmpty() && root != null && appUnlocked) {
      renderNav();
      render(false);
    }
  }

  public Images feedImages() {
    return images;
  }

  public void refreshFeed() {
    refresh(true);
  }

  public void createPost(boolean photo) {
    memoryEditor = new MemoryEditor(photo);
    memoryEditor.show();
  }

  public boolean saved(SocialFeed.Post post) {
    return prefs()
        .getStringSet("saved-posts:" + actor(), Collections.emptySet())
        .contains(post.key());
  }

  public void savePost(SocialFeed.Post post) {
    Set<String> keys =
        new HashSet<>(prefs().getStringSet("saved-posts:" + actor(), Collections.emptySet()));
    if (!keys.remove(post.key())) keys.add(post.key());
    prefs().edit().putStringSet("saved-posts:" + actor(), keys).apply();
    if (feed != null) {
      feed.savedOnly(savedPosts);
      feed.submit(memories, true);
    }
  }

  private LinearLayout memoriesSwitcher(int active) {
    LinearLayout bar = u.row(3);
    bar.setBackground(u.shape(Ui.PALE, 100, 0x186b5cb5));
    bar.setPadding(u.dp(3), u.dp(3), u.dp(3), u.dp(3));
    String[] names = {"All", "Photos", "Quotes", "Music"};
    String[] symbols = {"days", "photos", "quote", "music"};
    for (int i = 0; i < names.length; i++) {
      final int idx = i;
      boolean selected = active == i;
      Button btn = u.textButton(names[i], () -> {
        if (idx == 3) {
          select(2);
        } else {
          if (idx == 0) photoSection = "all";
          memoryFilter = idx;
          if (screen != 1) {
            select(1);
          } else {
            clearFeedCache(1);
            render(false);
          }
        }
      });
      btn.setTextSize(12);
      btn.setTextColor(selected ? 0xff6c5ce7 : Ui.MUTED);
      Compat.font(btn, R.font.dm_sans, selected ? 700 : 600);
      btn.setMinHeight(u.dp(32));
      btn.setMinimumHeight(u.dp(32));
      Glyph.leading(btn, symbols[i], selected ? 0xff6c5ce7 : Ui.MUTED, 13, 5);
      btn.setPadding(u.dp(4), 0, u.dp(4), 0);
      btn.setContentDescription(names[i] + " in our memories");
      btn.setBackground(u.shape(selected ? Color.WHITE : Color.TRANSPARENT, 100, selected ? 0x186b5cb5 : 0));
      btn.setSelected(selected);
      bar.addView(btn, new LinearLayout.LayoutParams(0, u.dp(32), 1));
    }
    return bar;
  }

  void refreshHomeExtras() {
    if (homeExtras != null) homeExtras.update();
  }

  void openLoveJar() {
    if (messages != null) messages.open();
  }

  void searchMomentMusic() {
    searchMusic(-1);
  }

  public void react(SocialFeed.Post post, boolean liked, View anchor) {
    queueSocial(
        object(
            "action",
            "setLike",
            "kind",
            post.kind,
            "id",
            post.id,
            "actor",
            actor(),
            "liked",
            liked,
            "operationId",
            UUID.randomUUID().toString()),
        null);
  }

  public void reactEmoji(SocialFeed.Post post, String emoji, View anchor) {
    String next = post.reaction(actor()).equals(emoji) ? "" : emoji;
    queueSocial(
        object(
            "action",
            "setReaction",
            "kind",
            post.kind,
            "id",
            post.id,
            "actor",
            actor(),
            "reaction",
            next,
            "operationId",
            UUID.randomUUID().toString()),
        null);
  }

  public void explore(SocialFeed.Post post) {
    if (post.kind.equals("photo")) photoViewer(array(memories, "photos"), post.index);
    else
      new AlertDialog.Builder(this)
          .setTitle(post.name() + " · " + post.value.optString("date"))
          .setMessage(
              post.value.optString("text")
                  + (post.value.optString("note").isEmpty()
                      ? ""
                      : "\n\n" + post.value.optString("note")))
          .setPositiveButton("Close", null)
          .setNeutralButton("Comments", (d, w) -> comments(post))
          .show();
  }

  private SocialFeed.Post currentPost(SocialFeed.Post post) {
    JSONArray values = array(memories, post.kind.equals("photo") ? "photos" : "quotes");
    for (int i = 0; i < values.length(); i++) {
      JSONObject item = values.optJSONObject(i);
      if (item != null && post.id.equals(item.optString("id", item.optString("editKey"))))
        return new SocialFeed.Post(item, post.kind, i);
    }
    return post;
  }

  private void queueSocial(JSONObject body, Runnable done) {
    final int token = epoch;
    socialWrites.execute(
        () -> {
          try {
            api.store.enqueue("/api/memories", body);
            JSONObject value = api.cached("/memories.json", true);
            main.post(
                () -> {
                  if (token != epoch || isDestroyed()) return;
                  memories = value;
                  if (feed != null) feed.submit(memories, true);
                  updateConnection("");
                  if (done != null) done.run();
                  refresh(false);
                });
          } catch (Exception error) {
            main.post(() -> toast(message(error)));
          }
        });
  }

  public void more(SocialFeed.Post original, View anchor) {
    SocialFeed.Post post = currentPost(original);
    Ui.Sheet sheet = u.sheet("A little moment", post.name() + "’s " + post.kind);
    sheet.item(
        "Edit post",
        "Update your words or photo details",
        "✎",
        false,
        () -> {
          memoryEditor = new MemoryEditor(post.kind.equals("photo"), post.value);
          memoryEditor.show();
        });
    final String copyContent = post.kind.equals("photo") ? post.value.optString("caption").trim() : post.value.optString("text").trim();
    if (!copyContent.isEmpty()) {
      sheet.item(
          post.kind.equals("photo") ? "Copy caption" : "Copy quote",
          "Copy to your clipboard",
          "⧉",
          false,
          () -> {
            android.content.ClipboardManager cm = (android.content.ClipboardManager) getSystemService(CLIPBOARD_SERVICE);
            if (cm != null) cm.setPrimaryClip(android.content.ClipData.newPlainText("Asechka", copyContent));
            Motion.haptic(root, false);
            toast(post.kind.equals("photo") ? "Caption copied ♡" : "Quote copied ♡");
          });
    }
    sheet.item(
        saved(post) ? "Remove from saved" : "Save post",
        "Keep this one close on your phone",
        "☆",
        false,
        () -> savePost(post));
    sheet.item(
        "Delete post",
        "Remove it from our shared collection",
        "−",
        true,
        () ->
            new AlertDialog.Builder(this)
                .setTitle("Delete this post?")
                .setMessage("This removes it on both phones and the website.")
                .setNegativeButton("Keep it", null)
                .setPositiveButton(
                    "Delete",
                    (d, w) ->
                        queueSocial(
                            object(
                                "action",
                                post.kind.equals("photo") ? "removePhoto" : "removeQuote",
                                "id",
                                post.id,
                                "expectedVersion",
                                post.value.optString("editVersion"),
                                "operationId",
                                UUID.randomUUID().toString()),
                            null))
                .show());
    track(sheet);
    sheet.show();
  }

  public void comments(SocialFeed.Post original) {
    final String draftKey = "comment-draft:" + actor() + ":" + original.key();
    LinearLayout body = u.column();
    body.setPadding(u.dp(18), u.dp(12), u.dp(18), u.dp(16));
    body.setBackground(u.topRoundedShape(Ui.BG, 28, 0x246b5cb5));
    body.setClipToOutline(true);
    View handle = new View(this);
    handle.setBackground(u.shape(0xffc8c8db, 3));
    LinearLayout.LayoutParams hp = new LinearLayout.LayoutParams(u.dp(38), u.dp(4));
    hp.gravity = Gravity.CENTER;
    hp.bottomMargin = u.dp(12);
    body.addView(handle, hp);
    LinearLayout header = u.row(8);
    LinearLayout titleCol = u.column();
    titleCol.addView(u.title("A little conversation", 20));
    u.add(titleCol, u.text("On " + original.name() + "’s " + original.kind, 12, Ui.MUTED), 3);
    header.addView(titleCol, new LinearLayout.LayoutParams(0, -2, 1));
    Button close = u.pillButton("Done", false, null);
    header.addView(close);
    body.addView(header);
    LinearLayout list = u.column();
    list.setPadding(0, u.dp(6), 0, u.dp(10));
    ScrollView messages = u.scroll(list);
    body.addView(messages, new LinearLayout.LayoutParams(-1, 0, 1));
    HorizontalScrollView quickScroll = new HorizontalScrollView(this);
    quickScroll.setHorizontalScrollBarEnabled(false);
    LinearLayout quickRow = u.row(7);
    quickRow.setPadding(0, u.dp(4), 0, u.dp(2));
    quickScroll.addView(quickRow);
    u.add(body, quickScroll, 4);
    LinearLayout entry = u.row(10);
    entry.setPadding(u.dp(10), u.dp(8), u.dp(10), u.dp(8));
    entry.setBackground(u.shape(Color.WHITE, 22, 0x206b5cb5));
    EditText input = u.input("Leave a little love…", "", 1000, true);
    for (String quickText : new String[] {"Love this ♡", "So cute 🥺", "Miss you", "My favorite ✨"}) {
      TextView chip = u.text(quickText, 12, 0xff6c5ce7);
      Compat.font(chip, R.font.dm_sans, 600);
      chip.setPadding(u.dp(12), u.dp(7), u.dp(12), u.dp(7));
      chip.setBackground(u.shape(Color.WHITE, 100, 0x206b5cb5));
      chip.setOnClickListener(v -> {
        Motion.haptic(v, false);
        input.setText(quickText);
        input.setSelection(quickText.length());
      });
      quickRow.addView(chip);
    }
    input.setMinLines(1);
    input.setMaxLines(4);
    input.setMinHeight(u.dp(40));
    input.setBackgroundColor(Color.TRANSPARENT);
    input.setPadding(u.dp(8), u.dp(8), u.dp(8), u.dp(8));
    JSONObject draft = api.store.read(draftKey);
    if (draft != null) input.setText(draft.optString("text"));
    entry.addView(input, new LinearLayout.LayoutParams(0, -2, 1));
    Button send = u.pillButton("Send", true, null);
    entry.addView(send);
    u.add(body, entry, 8);
    Dialog dialog =
        new Dialog(this) {
          @Override
          public boolean dispatchTouchEvent(MotionEvent ev) {
            Ui.dismissKeyboardOnOutsideTap(MainActivity.this, getWindow(), ev, body);
            return super.dispatchTouchEvent(ev);
          }
        };
    dialog.requestWindowFeature(Window.FEATURE_NO_TITLE);
    body.setClickable(true);
    FrameLayout commentBackdrop = new FrameLayout(this);
    commentBackdrop.setOnClickListener(v -> dialog.dismiss());
    FrameLayout.LayoutParams cbp =
        new FrameLayout.LayoutParams(
            Math.min(getResources().getDisplayMetrics().widthPixels, u.dp(560)),
            (int) (getResources().getDisplayMetrics().heightPixels * .82f),
            Gravity.BOTTOM | Gravity.CENTER_HORIZONTAL);
    commentBackdrop.addView(body, cbp);
    dialog.setContentView(commentBackdrop);
    track(dialog);
    dialog.show();
    Window cw = dialog.getWindow();
    if (cw != null) {
      u.configureDialogWindow(cw, true, Ui.BG, true);
      cw.addFlags(WindowManager.LayoutParams.FLAG_DIM_BEHIND);
      cw.setLayout(-1, -1);
      WindowManager.LayoutParams clp = cw.getAttributes();
      clp.dimAmount = .32f;
      clp.gravity = Gravity.BOTTOM;
      cw.setAttributes(clp);
      cw.setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_NOTHING);
    }
    commentBackdrop.setOnApplyWindowInsetsListener(
        (v, insets) -> {
          body.setPadding(u.dp(18), u.dp(12), u.dp(18), u.dp(14) + Ui.bottomInset(insets));
          return insets;
        });
    commentBackdrop.requestApplyInsets();
    if (motion()) {
      body.setTranslationY(u.dp(56));
      body.setAlpha(0f);
      body.animate().translationY(0f).alpha(1f).withLayer().setDuration(240).setInterpolator(Motion.SPRING_OUT).start();
    }
    Runnable[] update = {null};
    update[0] =
        () -> {
          list.removeAllViews();
          JSONArray rows = currentPost(original).comments();
          if (rows.length() == 0)
            u.add(list, u.text("Be the first to leave a little love. ♡", 15, Ui.MUTED), 26);
          for (int i = 0; i < rows.length(); i++) {
            JSONObject comment = rows.optJSONObject(i);
            if (comment == null) continue;
            LinearLayout bubble = u.card(list, Color.WHITE);
            u.add(bubble, u.text(SocialFeed.nameOf(comment.optString("author")), 13, Ui.PURPLE), 0);
            u.add(bubble, u.text(comment.optString("text"), 15, Ui.INK), 6);
            String stamp = comment.optString("createdAt");
            u.add(
                bubble,
                u.text(stamp.length() > 10 ? stamp.substring(0, 10) : "Just now", 11, Ui.MUTED),
                6);
            if (comment.optString("author").equals(actor()))
              bubble.setOnLongClickListener(
                  v -> {
                    new AlertDialog.Builder(this)
                        .setTitle("Remove your comment?")
                        .setNegativeButton("Keep", null)
                        .setPositiveButton(
                            "Remove",
                            (d, w) ->
                                queueSocial(
                                    object(
                                        "action",
                                        "removeComment",
                                        "kind",
                                        original.kind,
                                        "id",
                                        original.id,
                                        "actor",
                                        actor(),
                                        "commentId",
                                        comment.optString("id"),
                                        "operationId",
                                        UUID.randomUUID().toString()),
                                    update[0]))
                        .show();
                    return true;
                  });
          }
          Motion.install(list);
        };
    update[0].run();
    activeConversationRefresh = update[0];
    send.setOnClickListener(
        v -> {
          String text = input.getText().toString().trim();
          if (text.isEmpty()) return;
          send.setEnabled(false);
          JSONObject bodyValue =
              object(
                  "action",
                  "addComment",
                  "kind",
                  original.kind,
                  "id",
                  original.id,
                  "actor",
                  actor(),
                  "text",
                  text,
                  "operationId",
                  UUID.randomUUID().toString());
          request(
              () -> {
                api.store.enqueue("/api/memories", bodyValue);
                api.store.write(draftKey, object("text", ""));
                return api.cached("/memories.json", true);
              },
              value -> {
                memories = value;
                input.setText("");
                send.setEnabled(true);
                update[0].run();
                messages.post(() -> messages.fullScroll(View.FOCUS_DOWN));
                if (feed != null) feed.submit(memories, true);
                updateConnection("");
                refresh(false);
                Motion.haptic(send, true);
              },
              error -> {
                send.setEnabled(true);
                toast(message(error));
              });
        });
    close.setOnClickListener(v -> dialog.dismiss());
    dialog.setOnDismissListener(
        d -> {
          try {
            api.store.write(draftKey, object("text", input.getText().toString()));
          } catch (Exception ignored) {
          }
          if (activeDialog == dialog) activeDialog = null;
          activeConversationRefresh = null;
          if (root != null) render(true);
        });
    Motion.install(body);
  }

  private void heading(String eyebrow, String title, String description) {
    if (!eyebrow.isEmpty()) u.add(content, u.label(eyebrow), 6);
    u.add(content, u.title(title, 30), eyebrow.isEmpty() ? 0 : 10);
    if (!description.isEmpty()) u.add(content, u.text(description, 17, Ui.MUTED), 8);
  }

  private void restoreSaved() {
    try {
      memories = api.cached("/memories.json", true);
      music = api.cached("/api/music", true);
      together = api.cached("/api/together", true);
      daily = api.cached("/api/daily-memory", true);
      translations = api.store.read("last-translation:" + person());
      JSONObject state = api.store.read("word-draft:" + person());
      if (state != null) {
        wordDraft = state.optString("text");
        sourceChoice = state.optInt("source");
        toneChoice = state.optInt("tone");
        applyProfile();

        JSONArray choices = state.optJSONArray("targets");
        if (choices != null)
          for (int i = 0; i < 5; i++) targetChoices[i] = choices.optBoolean(i, true);
      }
      connectionMessage =
          api.connected()
              ? "Saved on this phone · checking for updates…"
              : "Offline · showing content saved on this phone";
    } catch (Exception ignored) {
    }
  }

  private void persistWords() {
    if (api == null || !api.canOpen()) return;
    try {
      JSONArray targets = new JSONArray();
      for (boolean choice : targetChoices) targets.put(choice);
      api.store.write(
          "word-draft:" + person(),
          object(
              "text",
              wordDraft,
              "source",
              sourceChoice,
              "tone",
              toneChoice,
              "speaker",
              speakerChoice,
              "recipient",
              recipientChoice,
              "targets",
              targets));
    } catch (Exception error) {
      toast(error.getMessage());
    }
  }

  private void draftChanged() {
    main.removeCallbacks(saveWords);
    main.postDelayed(saveWords, 400);
  }

  private void refresh(boolean manual) {
    if (!appUnlocked || !api.canOpen()) return;
    if (refreshing || mutating) {
      if (manual) refreshAgain = true;
      return;
    }
    refreshAgain = false;
    refreshing = true;
    String before = visibleData();
    if (manual && notice != null) notice.setText("Saving the latest content on your phone…");
    request(
        () -> {
          api.syncPending();
          if (!pushDeviceRegistered) {
            pushDeviceRegistered = true;
            api.registerPushDevice(actor());
          }
          final JSONObject result = new JSONObject();
          String[] paths = {
            "/memories.json",
            "/api/music",
            "/api/together",
            "/api/daily-memory",
            "/api/keepsakes",
            "/api/journal",
            "/api/camera",
            "/api/vault"
          };
          List<Future<?>> futures = new ArrayList<>();
          for (final String path : paths) {
            futures.add(
                work.submit(
                    () -> {
                      try {
                        JSONObject val = api.get(path);
                        synchronized (result) {
                          result.put(path, val);
                        }
                      } catch (Exception error) {
                        if (!path.equals("/api/vault")) {
                          synchronized (result) {
                            try {
                              result.put("error", message(error));
                            } catch (JSONException ignored) {
                            }
                          }
                        }
                      }
                    }));
          }
          for (Future<?> f : futures) {
            try {
              f.get(20, TimeUnit.SECONDS);
            } catch (Exception ignored) {
            }
          }
          return result;
        },
        result -> {
          refreshing = false;
          if (result.has("/memories.json")) memories = result.optJSONObject("/memories.json");
          if (result.has("/api/music")) music = result.optJSONObject("/api/music");
          if (result.has("/api/together")) {
            together = result.optJSONObject("/api/together");
            SyncJob.notifyPartnerUpdates(this, together);
          }
          if (result.has("/api/daily-memory")) daily = result.optJSONObject("/api/daily-memory");
          if (messages != null) messages.check();
          UniverseWidgets.updateAll(this);
          if (activeConversationRefresh != null) activeConversationRefresh.run();
          if (homeExtras != null) homeExtras.update();
          if (api.connected() && api.signedIn() && result.optString("error", "").isEmpty()) {
            lastSyncedAt = System.currentTimeMillis();
            prefs().edit().putLong("last-synced-at", lastSyncedAt).apply();
          }
          updateConnection(result.optString("error", ""));
          String after = visibleData();
          if (root != null && activeDialog == null && screen != 4 && !before.equals(after))
            render(true);
          if (!prefetching) {
            prefetching = true;
            work.execute(
                () -> {
                  int missing = api.prefetchMedia();
                  prefetching = false;
                  main.post(
                      () -> {
                        if (root != null)
                          updateConnection(
                              missing > 0
                                  ? missing + " images still need a connection to finish saving"
                                  : "");
                      });
                });
          }
          if (refreshAgain && appUnlocked) refresh(true);
        },
        error -> {
          refreshing = false;
          updateConnection(message(error));
          if (refreshAgain && appUnlocked) refresh(true);
        });
  }

  private String visibleData() {
    StringBuilder value = new StringBuilder();
    for (JSONObject item : new JSONObject[] {memories, music, together, daily}) {
      if (item == null) continue;
      JSONObject copy = OfflineStore.copy(item);
      // Heart counters update their small Home card; they do not rebuild the photo feed.
      if (item == together)
        for (String key :
            new String[] {
              "messages",
              "heartDays",
              "hearts",
              "heartVibes",
              "statusNotes",
              "nudges",
              "dailyPrompt",
              "heartReceipts",
              "heartReceipt",
              "heartStreak",
              "streakStatus",
              "updatedAt"
            }) copy.remove(key);
      for (String key : new String[] {"_savedAt", "_offline", "_needsSignIn", "_pending"})
        copy.remove(key);
      value.append(OfflineStore.canonical(copy));
    }
    return value.toString();
  }

  private void updateConnection(String error) {
    boolean offline = !api.connected() || (memories != null && memories.optBoolean("_offline"));
    int count = api.store.visiblePending(!offline);
    boolean hasConflicts = api.store.conflicts();
    if (!api.signedIn()) {
      connectionMessage = "●  Reconnect with our code to sync";
    } else if (offline) {
      connectionMessage =
          count > 0
              ? "●  Offline · " + count + " queued — Tap to retry"
              : "●  Offline · Saved on this phone";
    } else if (count > 0 || hasConflicts) {
      connectionMessage =
          hasConflicts
              ? "●  Changes need review — Tap"
              : "●  Syncing " + count + " queued — Tap to retry";
    } else {
      connectionMessage = (liveConnected ? "●  Live · " : "●  Synced · ") + lastSyncedLabel();
    }
    if (!error.isEmpty()) connectionMessage += " · " + error;
    if (notice != null) {
      if (!connectionMessage.equals(notice.getText().toString())) {
        notice.setText(connectionMessage);
      }
      int targetColor = (offline || count > 0 || hasConflicts) ? 0xff8a5311 : Ui.MUTED;
      if (notice.getCurrentTextColor() != targetColor) {
        notice.setTextColor(targetColor);
      }
    }
    updateLiveSocket();
  }

  private void showOutbox() {
    JSONArray items = api.store.queue();
    if (items.length() == 0) {
      new AlertDialog.Builder(this)
          .setTitle("Saved on your phone")
          .setMessage(
              lastSyncedLabel()
                  + "\n\nContent and downloaded photos stay available offline. The app checks for updates"
                  + " every minute while open and when the connection returns. New translations and"
                  + " catalog searches need internet.")
          .setPositiveButton("Done", null)
          .show();
      return;
    }
    String[] names = new String[items.length()];
    for (int i = 0; i < items.length(); i++) {
      JSONObject row = items.optJSONObject(i), body = row.optJSONObject("body");
      names[i] =
          (row.optString("path").equals("/api/music")
                  ? "Song #" + body.optInt("rank")
                  : body.optString(
                      "title",
                      body.optString("action").equals("sendHeart")
                          ? "A little heart"
                          : "A shared wish"))
              + " · "
              + (row.optString("status").equals("pending") ? "waiting to sync" : "needs review");
    }
    new AlertDialog.Builder(this)
        .setTitle("Changes saved on this phone")
        .setItems(
            names,
            (dialog, index) -> {
              JSONObject row = items.optJSONObject(index);
              String error =
                  row.optString(
                      "error",
                      "This change is saved. It will sync when internet and your session are"
                          + " available.");
              AlertDialog.Builder review =
                  new AlertDialog.Builder(this)
                      .setTitle(names[index])
                      .setMessage(
                          error
                              + "\n\nYour saved change:\n"
                              + describeChange(row)
                              + "\n\nWebsite version:\n"
                              + describeServer(row))
                      .setNegativeButton("Close", null);
              if (row.optString("status").equals("conflict")) {
                review.setNeutralButton("Keep website version", (d, w) -> outboxAction(row, false));
                review.setPositiveButton("Apply my change", (d, w) -> outboxAction(row, true));
              } else if (!row.optString("status").equals("pending")) {
                review.setNeutralButton("Discard", (d, w) -> outboxAction(row, false));
                review.setPositiveButton("Retry now", (d, w) -> outboxRetry(row));
              } else review.setPositiveButton("Sync now", (d, w) -> { api.retryNow(); refresh(true); });
              review.show();
            })
        .setNegativeButton("Close", null)
        .show();
  }

  private String describeChange(JSONObject row) {
    JSONObject b = row.optJSONObject("body");
    if (row.optString("path").equals("/api/journal")
        || row.optString("path").equals("/api/keepsakes"))
      return b.optString("title")
          + "\n"
          + b.optString("text")
          + "\n"
          + b.optString("meaning")
          + "\n"
          + b.optString("note")
          + "\n"
          + b.optString("startedTalkingAt");
    if (row.optString("path").equals("/api/memories"))
      return (b.optString("action").equals("addPhoto")
              ? "Photo · " + b.optString("caption")
              : b.optString("text"))
          + "\n"
          + b.optString("date")
          + "\n"
          + b.optString("note");
    return b.optString(
            "title",
            row.optString("path").equals("/api/music")
                ? "Song #" + b.optInt("rank")
                : "Shared wish")
        + "\n"
        + b.optString("note");
  }

  private String describeServer(JSONObject row) {
    String path = row.optString("path");
    JSONObject b = row.optJSONObject("body"), data = api.store.base(path);
    if (path.equals("/api/journal") || path.equals("/api/keepsakes")) {
      JSONObject item = BookProjection.find(data, b);
      return item == null
          ? "This entry is not shared yet."
          : item.optString("title")
              + "\n"
              + item.optString("text")
              + "\n"
              + item.optString("meaning")
              + "\n"
              + item.optString("note")
              + "\n"
              + item.optString("startedTalkingAt");
    }
    if (path.equals("/api/memories")) {
      JSONArray entries =
          array(data, b.optString("action").equals("addPhoto") ? "photos" : "quotes");
      for (int i = 0; i < entries.length(); i++) {
        JSONObject item = at(entries, i);
        if (item.optString("id").equals(b.optString("operationId")))
          return item.optString("text", item.optString("caption")) + "\n" + item.optString("date");
      }
      return "This addition has not been shared yet.";
    }
    JSONArray list = array(data, path.equals("/api/music") ? "tracks" : "bucketList");
    for (int i = 0; i < list.length(); i++) {
      JSONObject item = at(list, i);
      if (path.equals("/api/music")
          ? item.optInt("rank") == b.optInt("rank")
          : item.optString("id").equals(b.optString("id")))
        return item.optString("title")
            + "\n"
            + item.optString("place")
            + "\n"
            + item.optString("note")
            + (item.has("completed")
                ? (item.optBoolean("completed") ? "\nCompleted" : "\nStill dreaming")
                : "");
    }
    return "No item in this place on the website.";
  }

  private void outboxRetry(JSONObject row) {
    request(
        () -> {
          api.store.retryEntry(row.optString("id"));
          api.retryNow();
          return new JSONObject();
        },
        data -> {
          restoreSaved();
          render(true);
          refresh(true);
        },
        this::failure);
  }

  private void outboxAction(JSONObject row, boolean apply) {
    request(
        () -> {
          if (apply) {
            if (!api.connected() || !api.signedIn())
              throw new ApiClient.ApiError(
                  "Reconnect with our code before resolving this change.", 0);
            JSONObject latest = api.get(row.getString("path"));
            if (latest.optBoolean("_offline"))
              throw new ApiClient.ApiError(
                  "Connect to load the latest version before resolving this change.", 0);
            api.store.resolve(row);
          } else api.store.discardEntity(row);
          return new JSONObject();
        },
        data -> {
          restoreSaved();
          render(true);
          refresh(true);
        },
        this::failure);
  }

  private void expired() {
    if (api.store.unlocked()) {
      refreshing = false;
      mutating = false;
      updateConnection("");
      toast("Your saved content is available. Reconnect with our code in settings to sync.");
      return;
    }
    epoch++;
    refreshing = false;
    mutating = false;
    api.clearSession();
    showLogin();
  }

  private boolean isUnauthorized(Exception e) {
    return e instanceof ApiClient.ApiError && ((ApiClient.ApiError) e).status == 401;
  }

  private void request(
      Callable<JSONObject> action, Consumer<JSONObject> success, Consumer<Exception> failure) {
    final int token = epoch;
    work.execute(
        () -> {
          try {
            JSONObject result = action.call();
            main.post(
                () -> {
                  if (token == epoch && !isFinishing() && !isDestroyed()) success.accept(result);
                });
          } catch (Exception e) {
            main.post(
                () -> {
                  if (token == epoch && !isFinishing() && !isDestroyed()) failure.accept(e);
                });
          }
        });
  }

  private void failure(Exception e) {
    if (isUnauthorized(e)) expired();
    else toast(message(e));
  }

  private String message(Exception e) {
    return e instanceof IOException
        ? e.getMessage()
        : "Our connection needs a moment. Your edits are still here; try again.";
  }

  private void toast(String text) {
    Toast.makeText(this, text, Toast.LENGTH_LONG).show();
  }

  @Override
  public boolean dispatchTouchEvent(MotionEvent ev) {
    Ui.dismissKeyboardOnOutsideTap(this, getWindow(), ev, root);
    return super.dispatchTouchEvent(ev);
  }

  private void hideKeyboard() {
    View focus = getCurrentFocus();
    IBinder token = focus != null ? focus.getWindowToken() : getWindow().getDecorView().getWindowToken();
    if (token != null)
      ((InputMethodManager) getSystemService(INPUT_METHOD_SERVICE))
          .hideSoftInputFromWindow(token, 0);
  }

  private JSONObject object(Object... pairs) {
    JSONObject result = new JSONObject();
    try {
      for (int i = 0; i < pairs.length; i += 2)
        result.put((String) pairs[i], pairs[i + 1] == null ? JSONObject.NULL : pairs[i + 1]);
    } catch (JSONException e) {
      throw new IllegalArgumentException(e);
    }
    return result;
  }

  private JSONArray array(JSONObject parent, String key) {
    JSONArray a = parent == null ? null : parent.optJSONArray(key);
    return a == null ? new JSONArray() : a;
  }

  private JSONObject at(JSONArray a, int i) {
    JSONObject o = a.optJSONObject(i);
    return o == null ? new JSONObject() : o;
  }

  private boolean writable(JSONObject data) {
    return data != null && data.optBoolean("writable");
  }

  private void empty(LinearLayout parent, String title, String subtitle) {
    LinearLayout card = u.card(parent, Color.WHITE);
    u.add(card, u.text("✧", 34, Ui.PURPLE), 0);
    u.add(card, u.title(title, 21), 8);
    u.add(card, u.text(subtitle, 14, Ui.MUTED), 8);
  }

  private String date(String value) {
    try {
      return Dates.display(value);
    } catch (Exception e) {
      return value;
    }
  }

  private void openLink(String url) {
    try {
      Uri uri = Uri.parse(url);
      if (!"https".equals(uri.getScheme())) return;
      startActivity(new Intent(Intent.ACTION_VIEW, uri).addCategory(Intent.CATEGORY_BROWSABLE));
    } catch (ActivityNotFoundException e) {
      toast("Install a browser or music app to open this link.");
    }
  }

  private void home() {
    u.add(content, u.text("Welcome home, " + person() + " ♡", 14, Ui.PURPLE), 4);
    heading(
        isAsnat() ? "FOR ASNAT. MY ASECHKA." : "FOR US. FROM YOUSSEF.",
        isAsnat() ? "My favorite\nlittle universe." : "Our favorite\nlittle universe.",
        "Of all the people, in all the places,\nsomehow my heart keeps finding you.");
    LinearLayout hero = u.card(content, Ui.BLUE);
    u.add(hero, u.title(isAsnat() ? "It’s you, Asechka. ♡" : "Our little universe. ♡", 24), 0);
    u.add(hero, u.text("Two people. One little corner of the universe.", 14, Ui.MUTED), 8);
    ImageView art = u.image(hero, "Two cats in our little universe", 210);
    images.load("/assets/our-little-universe.png", art);
    LinearLayout actions = u.actions();
    Button letter = u.button(isAsnat() ? "Your letter" : "Letter to Asnat", true, this::letter);
    actions.addView(letter, new LinearLayout.LayoutParams(0, -2, 1));
    Button love = u.button("Send a little love ♡", false, () -> localLove(loveAnchor()));
    actions.addView(love, new LinearLayout.LayoutParams(0, -2, 1));
    u.add(content, actions, 18);
    LinearLayout moment = u.card(content, Color.WHITE);
    u.add(moment, u.label("A LITTLE MOMENT, JUST FOR US"), 0);
    timer = u.title("", 22);
    u.add(moment, timer, 10);
    updateTimer();
    long target = Dates.instant("2026-10-16T19:00:00Z");
    if (System.currentTimeMillis() < target) {
      TextView hints = u.text("No spoilers. Just a few butterflies.", 14, Ui.MUTED);
      u.add(moment, hints, 8);
      Button hint = u.button("A tiny hint?", false, null);
      String[] values = {
        "It starts with you.",
        "It has a little something to do with us.",
        "Maybe there’s a question I’ve been saving…"
      };
      hint.setOnClickListener(
          v -> {
            if (hintIndex < 3) hints.setText(values[hintIndex++]);
            hint.setEnabled(hintIndex < 3);
          });
      u.add(moment, hint, 10);
    } else
      u.add(
          moment,
          u.text(
              "Some things are better said in person. The next little chapter starts with us.",
              14,
              Ui.MUTED),
          8);
    LinearLayout shortcutRow = u.row(10);
    LinearLayout keepsakesCard = u.column();
    keepsakesCard.setPadding(u.dp(14), u.dp(14), u.dp(14), u.dp(14));
    keepsakesCard.setBackground(u.shape(Ui.PALE, 18, 0x266b5cb5));
    TextView kLabel = u.text("KEEPSAKES", 10, Ui.PURPLE);
    Compat.font(kLabel, R.font.dm_sans, 700);
    keepsakesCard.addView(kLabel);
    u.add(keepsakesCard, u.button("Since us · letters & little things", true, () -> book.show(true)), 8);
    shortcutRow.addView(keepsakesCard, new LinearLayout.LayoutParams(0, -1, 1));
    LinearLayout vocabCard = u.column();
    vocabCard.setPadding(u.dp(14), u.dp(14), u.dp(14), u.dp(14));
    vocabCard.setBackground(u.shape(Color.WHITE, 18, 0x226b5cb5));
    TextView vLabel = u.text("DICTIONARY", 10, Ui.PURPLE);
    Compat.font(vLabel, R.font.dm_sans, 700);
    vocabCard.addView(vLabel);
    u.add(vocabCard, u.button("Secret vocab", false, () -> book.show(false)), 8);
    shortcutRow.addView(vocabCard, new LinearLayout.LayoutParams(0, -1, 1));
    u.add(content, shortcutRow, 18);
    birthdayCard(content);
    dailyCard(content);
    u.add(content, u.label("THE LITTLE THINGS, THE BIG FEELINGS"), 28);
    feeling(
        "My favorite thought",
        "The one I keep coming back to.",
        "Even in the middle of an ordinary day, a thought of you makes everything feel a little"
            + " brighter.",
        Ui.BLUE);
    feeling(
        "My soft spot",
        "You have a very special place here.",
        "I love you, Asechka. In the quiet moments, in the little things, and in all the ways I’m"
            + " still learning to say.",
        Ui.PALE);
    feeling(
        "More moments with you",
        "That’s my kind of wish.",
        "More conversations. More little laughs. More time beside you. If I could wish for one"
            + " thing, it would be more of us.",
        0xFFF5F3ED);
    quoteCarousel();
    LinearLayout links = u.card(content, Color.WHITE);
    u.add(links, u.title("All our little things", 21), 0);
    u.add(links, u.button("Our photos  →", false, () -> select(1)), 14);
    u.add(links, u.button("Words worth keeping  →", false, () -> select(5)), 8);
    u.add(links, u.button("Our shared soundtrack  →", false, () -> select(2)), 8);
    u.add(links, u.button("Make a little plan  →", false, () -> select(3)), 8);
    u.add(links, u.button("Find our words  →", false, () -> select(4)), 8);
    u.add(content, u.text("Made with a whole lot of love. Only for you. ♡", 12, Ui.MUTED), 28);
  }

  private View loveAnchor() {
    return content;
  }

  private void localLove(View anchor) {
    localHearts++;
    Motion.hearts(anchor);
    Motion.haptic(anchor, true);
    toast(
        localHearts == 1
            ? "One little heart, just for you ♡"
            : localHearts + " little hearts. Still not enough to say it all ♡");
    if (motion())
      anchor
          .animate()
          .scaleX(.985f)
          .scaleY(.985f)
          .setDuration(130)
          .withEndAction(() -> anchor.animate().scaleX(1).scaleY(1).setDuration(180).start())
          .start();
  }

  private void updateTimer() {
    if (timer == null) return;
    long seconds =
        Math.max(
            0, (Dates.instant("2026-10-16T19:00:00Z") - System.currentTimeMillis() + 999) / 1000);
    timer.setText(
        seconds == 0
            ? "Our little moment is here. ✦"
            : String.format(
                Locale.US,
                "%02d d  :  %02d h  :  %02d m  :  %02d s",
                seconds / 86400,
                seconds / 3600 % 24,
                seconds / 60 % 60,
                seconds % 60));
  }

  private void quoteCarousel() {
    quoteCarousel(content);
  }

  private void quoteCarousel(LinearLayout parent) {
    JSONArray quotes = array(memories, "quotes");
    if (quotes.length() == 0) return;
    LinearLayout q = u.card(parent, Color.WHITE);
    quoteArtworkIndex = -1;
    u.add(q, u.label("WORDS I WANT US TO KEEP"), 0);
    quoteText = u.quote("", 22);
    quoteText.setPadding(u.dp(22), u.dp(24), u.dp(22), u.dp(24));
    quoteText.setGravity(Gravity.CENTER);
    FrameLayout words = new FrameLayout(this);
    words.setBackground(u.shape(Ui.BLUE, 18));
    words.setClipToOutline(true);
    quoteArtwork = Images.backdrop(this);
    quoteArtwork.setScaleType(ImageView.ScaleType.CENTER_CROP);
    quoteArtwork.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
    words.addView(quoteArtwork, new FrameLayout.LayoutParams(-1, -1));
    words.addView(quoteText, new FrameLayout.LayoutParams(-1, -2));
    u.add(q, words, 14);
    quoteCounter = u.text("", 12, Ui.MUTED);
    u.add(q, quoteCounter, 14);
    LinearLayout controls = u.row();
    Button prev = u.button("←", false, () -> nextQuote(-1));
    prev.setContentDescription("Previous quote");
    controls.addView(prev, new LinearLayout.LayoutParams(0, -2, 1));
    quotePauseButton =
        u.button(
            quotePaused ? "Resume" : "Pause",
            false,
            () -> {
              quotePaused = !quotePaused;
              quotePauseButton.setText(quotePaused ? "Resume" : "Pause");
              quoteDue = android.os.SystemClock.uptimeMillis() + 8000;
            });
    controls.addView(quotePauseButton, new LinearLayout.LayoutParams(0, -2, 1));
    Button next = u.button("→", false, () -> nextQuote(1));
    next.setContentDescription("Next quote");
    controls.addView(next, new LinearLayout.LayoutParams(0, -2, 1));
    u.add(q, controls, 14);
    quoteText.setOnTouchListener(
        new View.OnTouchListener() {
          float downX, downY;
          boolean swipe;

          public boolean onTouch(View v, android.view.MotionEvent e) {
            if (e.getActionMasked() == android.view.MotionEvent.ACTION_DOWN) {
              downX = e.getX();
              downY = e.getY();
              swipe = false;
              return true;
            }
            if (e.getActionMasked() == android.view.MotionEvent.ACTION_MOVE
                && Math.abs(e.getX() - downX) > u.dp(20)
                && Math.abs(e.getX() - downX) > Math.abs(e.getY() - downY) * 1.4f) {
              swipe = true;
              v.getParent().requestDisallowInterceptTouchEvent(true);
            }
            if (e.getActionMasked() == android.view.MotionEvent.ACTION_UP) {
              if (swipe && Math.abs(e.getX() - downX) > u.dp(45)) {
                Motion.haptic(v, false);
                nextQuote(e.getX() < downX ? 1 : -1);
              }
              v.getParent().requestDisallowInterceptTouchEvent(false);
              return true;
            }
            return true;
          }
        });

    nextQuote(0);
  }

  private void nextQuote(int delta) {
    JSONArray quotes = array(memories, "quotes");
    if (quoteText == null || quotes.length() == 0) return;
    quoteDue = android.os.SystemClock.uptimeMillis() + 8000;
    quoteIndex = Compat.wrap(quoteIndex + delta, quotes.length());
    JSONObject q = at(quotes, quoteIndex);
    if (quoteArtwork != null) {
      quoteArtworkIndex =
          QuoteBackgrounds.next(
              q.optString("id", q.optString("text")), delta == 0 ? -1 : quoteArtworkIndex);
      images.load(QuoteBackgrounds.source(quoteArtworkIndex), quoteArtwork);
    }
    quoteText.setContentDescription(
        "Quote "
            + (quoteIndex + 1)
            + " of "
            + quotes.length()
            + ". "
            + q.optString("text")
            + ". Swipe left or right to change quote.");
    Motion.change(quoteText, "“" + q.optString("text") + "”", delta == 0 ? 1 : delta);
    quoteCounter.setText(
        (quoteIndex + 1)
            + " of "
            + quotes.length()
            + "  ·  "
            + date(q.optString("date"))
            + (quotePaused ? " · paused" : " · every 8 seconds"));
  }

  private void feeling(String title, String teaser, String reveal, int color) {
    LinearLayout card = u.card(content, color);
    TextView heading = u.title(title, 20);
    u.add(card, heading, 0);
    TextView text = u.text(teaser, 14, Ui.MUTED);
    u.add(card, text, 8);
    TextView tap = u.text("Tap for a little more  ↗", 12, Ui.PURPLE);
    u.add(card, tap, 12);
    card.setFocusable(true);
    card.setContentDescription(title + ". Tap to reveal a little feeling.");
    card.setOnClickListener(
        v -> {
          Motion.layout(card);
          boolean opened = Boolean.TRUE.equals(card.getTag());
          card.setTag(!opened);
          Motion.change(text, opened ? teaser : reveal, 1);
          tap.setText(opened ? "Tap for a little more  ↗" : "Keep this little feeling  ♡");
        });
  }

  private void letter() {
    Dialog dialog = new Dialog(this);
    dialog.requestWindowFeature(Window.FEATURE_NO_TITLE);
    LinearLayout card = u.column();
    card.setPadding(u.dp(22), u.dp(20), u.dp(22), u.dp(20));
    card.setBackground(u.shape(Ui.BG, 28, 0x266b5cb5));
    TextView hearts = u.handwritten("♡  ✦  ♡  ✧  ♡", 28);
    hearts.setTextColor(Ui.PURPLE);
    u.add(card, hearts, 0);
    u.add(card, u.label("A LETTER, JUST FOR YOU"), 8);
    u.add(card, u.handwritten("Dear Asechka,", 34), 6);
    LinearLayout paper = u.column();
    paper.setPadding(u.dp(18), u.dp(14), u.dp(18), u.dp(16));
    paper.setBackground(u.shape(Color.WHITE, 20, 0x1a6b5cb5));
    String[] paragraphs = {
      "Asnat to the world. Asechka to me.",
      "I wanted to make you something small, but filled with a feeling that isn’t small at all.",
      "I love you. And I love that, in a world this big, I get to know you. Just thinking about you"
          + " can turn the most ordinary moment into something I want to keep.",
      "This little website is a piece of that feeling. A few stars, two cats, and a whole lot of"
          + " things I wish I could say perfectly.",
      "There’s one more little thing I’ve been keeping close to my heart. I won’t give it away"
          + " here. Just save a moment for me on Friday.",
      "Until then, let this be your reminder: you mean so much to me.",
      "With all my love,\nme ♡"
    };
    for (int i = 0; i < paragraphs.length; i++) {
      TextView text = u.text(paragraphs[i], 16, Ui.INK);
      text.setLineSpacing(u.dp(4), 1f);
      text.setTextIsSelectable(true);
      u.add(paper, text, i == 0 ? 0 : 14);
    }
    ScrollView scroller = u.scroll(paper);
    scroller.setFillViewport(false);
    LinearLayout.LayoutParams sp = new LinearLayout.LayoutParams(-1, 0, 1);
    sp.topMargin = u.dp(12);
    card.addView(scroller, sp);
    u.add(card, u.button("Keep it close ♡", true, dialog::dismiss), 14);
    dialog.setContentView(card);
    track(dialog);
    dialog.show();
    if (dialog.getWindow() != null) {
      dialog.getWindow().setBackgroundDrawableResource(android.R.color.transparent);
      dialog
          .getWindow()
          .setLayout(
              Math.min(getResources().getDisplayMetrics().widthPixels - u.dp(28), u.dp(520)),
              (int) (getResources().getDisplayMetrics().heightPixels * .82f));
    }
  }

  private void dailyCard(LinearLayout parent) {
    LinearLayout c = u.card(parent, Ui.PALE);
    u.add(c, u.label("A LITTLE MEMORY, JUST FOR TODAY"), 0);
    if (daily != null) u.add(c, u.text(date(daily.optString("day")), 12, Ui.MUTED), 6);
    JSONObject memory = daily == null ? null : daily.optJSONObject("memory");
    if (memory == null) {
      u.add(c, u.title("So many days still ahead.", 21), 12);
      u.add(
          c,
          u.text(
              daily == null
                  ? "Finding today’s little memory…"
                  : "Our first memories will feel at home here.",
              14,
              Ui.MUTED),
          8);
      return;
    }
    String kind = memory.optString("kind");
    if (kind.equals("quote")) {
      TextView q = u.text("“" + memory.optString("text") + "”", 20, Ui.INK);
      q.setTextIsSelectable(true);
      u.add(c, q, 14);
    }
    if (kind.equals("photo")) {
      ImageView photo = u.image(c, memory.optString("caption", "Our little memory"), 210);
      images.load(memory.optString("image"), photo);
      photo.setOnClickListener(
          v ->
              photoViewer(
                  new JSONArray()
                      .put(
                          object(
                              "src",
                              memory.optString("image"),
                              "caption",
                              memory.optString("caption"))),
                  0));
      u.add(c, u.title(memory.optString("caption"), 18), 10);
    }
    if (kind.equals("song")) {
      ImageView art = u.image(c, memory.optString("album"), 170);
      images.load(memory.optString("artwork"), art);
      u.add(c, u.title(memory.optString("title"), 21), 12);
      u.add(c, u.text(memory.optString("artist"), 14, Ui.MUTED), 4);
      u.add(
          c,
          u.button("Listen in Apple Music  ↗", false, () -> openLink(memory.optString("url"))),
          12);
    }
    if (!memory.optString("note").isEmpty())
      u.add(c, u.text(memory.optString("note"), 14, Ui.MUTED), 10);
  }

  private String photoSource(JSONObject item) {
    return ApiClient.photoURL(item);
  }

  private void memories() {
    boolean photos = screen == 1;
    heading(
        photos ? "MOMENTS WORTH KEEPING" : "WORDS WORTH KEEPING",
        photos ? "Our favorite\npictures." : "A thousand little\nways to say it.",
        photos
            ? "The big days. The little days. Even the blurry ones."
            : "Words from both of us, finding their way home.");
    u.add(
        content,
        u.button(
            photos ? "＋  Add a photo" : "＋  Add a quote",
            true,
            () -> {
              memoryEditor = new MemoryEditor(photos);
              memoryEditor.show();
            }),
        18);
    if (!photos) quoteCarousel();
    if (memories == null) {
      empty(
          content,
          "Gathering our memories…",
          "Use refresh if our connection needs another moment.");
      return;
    }
    JSONArray list = array(memories, photos ? "photos" : "quotes");
    u.add(
        content,
        u.text(list.length() + (photos ? " favorite pictures" : " little quotes"), 12, Ui.MUTED),
        22);
    if (list.length() == 0) {
      empty(
          content,
          photos ? "Leaving room for our favorite days." : "A place for all those things we say.",
          "Add one here. It saves on your phone and is shared when you’re connected.");
      return;
    }
    int limit = photos ? photoLimit : quoteLimit;
    for (int i = list.length() - 1; i >= Math.max(0, list.length() - limit); i--) {
      final int index = i;
      JSONObject item = at(list, i);
      LinearLayout card = u.card(content, Color.WHITE);
      if (photos) {
        ImageView photo =
            u.image(card, item.optString("alt", item.optString("caption", "A picture of us")), 255);
        images.load(photoSource(item), photo);
        photo.setOnClickListener(v -> photoViewer(list, index));
        if (!item.optString("caption").isEmpty())
          u.add(card, u.title(item.optString("caption"), 18), 12);
        u.add(card, u.text("Tap to explore  ↗", 11, Ui.PURPLE), 8);
      } else {
        TextView savedQuote = u.quote("“" + item.optString("text") + "”", 20);
        savedQuote.setTextIsSelectable(true);
        u.add(card, savedQuote, 2);
        if (!item.optString("note").isEmpty())
          u.add(card, u.text(item.optString("note"), 13, Ui.MUTED), 12);
      }
      if (!item.optString("date").isEmpty())
        u.add(card, u.text(date(item.optString("date")), 11, Ui.MUTED), 12);
      if (item.optBoolean("pending"))
        u.add(card, u.text("Saved on this phone · waiting to sync", 11, Ui.PURPLE), 6);
    }
    if (list.length() > limit)
      u.add(
          content,
          u.button(
              "More little memories  ↓",
              false,
              () -> {
                if (photos) photoLimit += 8;
                else quoteLimit += 12;
                render(true);
              }),
          18);
  }

  private void photoViewer(JSONArray photos, int initial) {
    Dialog dialog = u.fullScreenDialog(0xFF15131D, false);
    LinearLayout layout = u.column();
    layout.setBackgroundColor(0xFF15131D);
    u.applyWindowInsets(layout, 16, 12, 16, 16);
    LinearLayout topBar = u.row(8);
    TextView topCounter = u.text("", 13, 0xFFE2DCF0);
    Compat.font(topCounter, R.font.dm_sans, 600);
    topBar.addView(topCounter, new LinearLayout.LayoutParams(0, -2, 1));
    Button close = u.pillButton("Close  ×", false, dialog::dismiss);
    close.setTextColor(Color.WHITE);
    close.setBackground(new android.graphics.drawable.RippleDrawable(android.content.res.ColorStateList.valueOf(0x33ffffff), u.shape(0x2effffff, 999, 0x38ffffff), null));
    topBar.addView(close);
    u.add(layout, topBar, 0);
    Ui.ZoomImage image = new Ui.ZoomImage(this);
    layout.addView(image, new LinearLayout.LayoutParams(-1, 0, 1));
    TextView caption = u.text("", 16, Color.WHITE);
    u.add(layout, caption, 12);
    TextView count = u.text("Pinch to zoom · drag to explore", 12, 0xFFCAC2DB);
    u.add(layout, count, 6);
    final int[] index = {initial};
    final int[] dir = {1};
    Runnable update =
        () -> {
          JSONObject item = at(photos, index[0]);
          image.reset();
          image.setContentDescription(item.optString("caption", "A picture of us"));
          images.load(photoSource(item), image);
          Motion.enter(image, dir[0]);
          caption.setText(item.optString("caption"));
          topCounter.setText((index[0] + 1) + " / " + photos.length());
          count.setText(photos.length() > 1 ? "Swipe · pinch to zoom · drag to explore" : "Pinch to zoom · drag to explore");
        };
    image.setOnSwipe(
        delta -> {
          if (photos.length() > 1) {
            dir[0] = delta;
            index[0] = Compat.wrap(index[0] + delta, photos.length());
            update.run();
          }
        });
    LinearLayout controls = u.row();
    Button prev =
        u.button(
            "← Previous",
            false,
            () -> {
              dir[0] = -1;
              index[0] = Compat.wrap(index[0] - 1, photos.length());
              update.run();
            });
    prev.setTextColor(Color.WHITE);
    prev.setBackground(new android.graphics.drawable.RippleDrawable(android.content.res.ColorStateList.valueOf(0x33ffffff), u.shape(0x26ffffff, 16, 0x2effffff), null));
    Button next =
        u.button(
            "Next →",
            false,
            () -> {
              dir[0] = 1;
              index[0] = (index[0] + 1) % photos.length();
              update.run();
            });
    next.setTextColor(Color.WHITE);
    next.setBackground(new android.graphics.drawable.RippleDrawable(android.content.res.ColorStateList.valueOf(0x33ffffff), u.shape(0x26ffffff, 16, 0x2effffff), null));
    controls.addView(prev, new LinearLayout.LayoutParams(0, -2, 1));
    controls.addView(next, new LinearLayout.LayoutParams(0, -2, 1));
    u.add(layout, controls, 14);
    if (photos.length() < 2) controls.setVisibility(View.GONE);
    dialog.setContentView(layout);
    track(dialog);
    dialog.show();
    layout.requestApplyInsets();
    update.run();
  }

  private JSONObject trackAt(int rank) {
    for (int i = 0; i < array(music, "tracks").length(); i++) {
      JSONObject t = at(array(music, "tracks"), i);
      if (t.optInt("rank") == rank) return t;
    }
    return null;
  }

  private void music() {
    u.add(content, memoriesSwitcher(3), 0);
    heading("OUR SOUNDTRACK", "Our music.", "Our Song of the Moment, plus our ten-song archive.");
    if(music!=null){
      JSONObject moment=music.optJSONObject("moment");
      LinearLayout momentCard=u.card(content,Ui.PALE);
      u.add(momentCard,u.label("SONG OF THE MOMENT"),0);
      if(moment!=null&&!moment.optString("title").isEmpty()){
        LinearLayout mRow=u.row(12);
        ImageView mArt=new ImageView(this);mArt.setScaleType(ImageView.ScaleType.CENTER_CROP);mArt.setBackground(u.shape(Color.WHITE,14));mArt.setClipToOutline(true);
        mRow.addView(mArt,new LinearLayout.LayoutParams(u.dp(64),u.dp(64)));images.load(moment.optString("artworkUrl"),mArt);
        LinearLayout mCopy=u.column();mCopy.addView(u.title(moment.optString("title"),17));u.add(mCopy,u.text(moment.optString("artist"),14,Ui.MUTED),4);
        if(!moment.optString("note").isEmpty())u.add(mCopy,u.text(moment.optString("note"),13,Ui.PURPLE),4);
        mRow.addView(mCopy,new LinearLayout.LayoutParams(0,-2,1));
        u.add(momentCard,mRow,10);
        LinearLayout mActions=u.row(8);
        Button listenBtn=u.button("Listen ↗",false,()->openLink(moment.optString("trackUrl")));
        Button swapBtn=u.button("Swap song",true,this::searchMomentMusic);
        swapBtn.setEnabled(writable(music));
        mActions.addView(listenBtn,new LinearLayout.LayoutParams(0,-2,1));
        mActions.addView(swapBtn,new LinearLayout.LayoutParams(0,-2,1));
        u.add(momentCard,mActions,12);
        if(writable(music))u.add(momentCard,u.textButton("Clear Song of the Moment",this::clearMomentSong),4);
      }else{
        u.add(momentCard,u.text("Pick one song that feels like right now. Swap it anytime in one tap.",14,Ui.MUTED),8);
        Button pickMoment=u.button("Pick Song of the Moment ♡",true,this::searchMomentMusic);
        pickMoment.setEnabled(writable(music));
        u.add(momentCard,pickMoment,12);
      }
    }
    Button find=u.button("Find a song for our Top 10",false,this::searchMusic);
    Glyph searchGlyph=new Glyph("search",Ui.PURPLE);
    searchGlyph.setBounds(0,0,u.dp(16),u.dp(16));
    android.text.SpannableStringBuilder findLabel=new android.text.SpannableStringBuilder("  Find a song for our Top 10");
    findLabel.setSpan(new android.text.style.ImageSpan(searchGlyph,Build.VERSION.SDK_INT>=29?android.text.style.DynamicDrawableSpan.ALIGN_CENTER:android.text.style.DynamicDrawableSpan.ALIGN_BASELINE),0,1,android.text.Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
    find.setText(findLabel);
    find.setContentDescription("Find a song for our Top 10");
    u.add(content,find,16);
    if(music==null){empty(content,"Gathering our soundtrack…","Your saved songs will appear here.");return;}
    if(!writable(music))u.add(content,u.text("Shared saving is being connected. You can still search and listen.",13,Ui.MUTED),16);
    u.add(content,u.label("OUR TOP 10 ARCHIVE"),18);
    for(int rank=1;rank<=10;rank++){
      final int spot=rank;
      JSONObject song=trackAt(rank);
      LinearLayout card=u.card(content,Color.WHITE),row=u.row(14);
      TextView number=u.text(String.format(Locale.US,"%02d",rank),13,Ui.PURPLE);
      Compat.font(number,R.font.dm_sans,700);
      row.addView(number,new LinearLayout.LayoutParams(u.dp(22),-2));
      if(song==null){
        row.addView(Glyph.view(this,"music",Ui.PURPLE),new LinearLayout.LayoutParams(u.dp(24),u.dp(32)));
        row.addView(u.text("A little space for our next favorite",15,Ui.MUTED),new LinearLayout.LayoutParams(0,-2,1));
        View add=Glyph.view(this,"plus",Ui.PURPLE);add.setContentDescription("Choose a song for spot "+rank);
        add.setEnabled(writable(music));add.setOnClickListener(v->searchMusic(spot));
        row.addView(add,new LinearLayout.LayoutParams(u.dp(32),u.dp(44)));
        row.setOnClickListener(v->{if(writable(music))searchMusic(spot);});
        u.add(card,row,0);continue;
      }
      ImageView art=new ImageView(this);art.setContentDescription(song.optString("album")+" album artwork");
      art.setScaleType(ImageView.ScaleType.CENTER_CROP);art.setBackground(u.shape(Ui.PALE,15));art.setClipToOutline(true);
      row.addView(art,new LinearLayout.LayoutParams(u.dp(70),u.dp(70)));images.load(song.optString("artworkUrl"),art);
      art.setOnClickListener(v->openLink(song.optString("trackUrl")));
      LinearLayout copy=u.column();u.add(copy,u.title(song.optString("title"),17),0);
      u.add(copy,u.text(song.optString("artist"),15,Ui.MUTED),4);
      row.addView(copy,new LinearLayout.LayoutParams(0,-2,1));
      ImageView more=Glyph.view(this,"more",Ui.PURPLE);more.setPadding(u.dp(9),u.dp(11),u.dp(9),u.dp(11));more.setContentDescription("Song options");
      more.setOnClickListener(v->{
        Ui.Sheet menu=u.sheet("Our song",song.optString("title"));
        menu.item("Set as Song of the Moment ♡","Feature this right now on Home","heart",false,()->confirmMomentSong(song));
        menu.item("Edit note","","words",false,()->chooseSong(song,spot));
        menu.item("Replace","Choose a different song","music",false,()->searchMusic(spot));
        menu.item("Remove","","close",true,()->removeSong(song));
        if(writable(music)){track(menu);menu.show();}
      });
      row.addView(more,new LinearLayout.LayoutParams(u.dp(40),u.dp(44)));u.add(card,row,0);
      if(song.optBoolean("pending"))u.add(card,u.text("Saved on phone · waiting to sync",12,Ui.PURPLE),14);
      if(!song.optString("note").isEmpty())u.add(card,u.text(song.optString("note"),15,Ui.INK),14);
      if(!song.optString("album").isEmpty())u.add(card,u.text(song.optString("album"),12,Ui.MUTED),12);
      LinearLayout listenRow=u.row(8);
      Button apple=u.textButton("Listen on Apple Music",()->openLink(song.optString("trackUrl")));
      apple.setTextSize(12);apple.setPadding(u.dp(10),u.dp(6),u.dp(10),u.dp(6));apple.setSingleLine(true);apple.setEllipsize(android.text.TextUtils.TruncateAt.END);
      Button spotify=u.textButton("Find on Spotify",()->{
        try{openLink("https://open.spotify.com/search/"+URLEncoder.encode(song.optString("title")+" "+song.optString("artist"),"UTF-8"));}catch(Exception ignored){}
      });
      spotify.setTextSize(12);spotify.setPadding(u.dp(10),u.dp(6),u.dp(10),u.dp(6));spotify.setSingleLine(true);spotify.setEllipsize(android.text.TextUtils.TruncateAt.END);
      listenRow.addView(apple,new LinearLayout.LayoutParams(0,-2,1));
      listenRow.addView(spotify,new LinearLayout.LayoutParams(0,-2,1));
      u.add(card,listenRow,10);
    }
  }

  private void searchMusic() {
    searchMusic(0);
  }

  private void searchMusic(int preferred) {
    LinearLayout body = u.column();
    body.setPadding(u.dp(20), u.dp(12), u.dp(20), u.dp(20));
    EditText query = u.input("Song, artist, or album", "", 120, false);
    query.setInputType(InputType.TYPE_CLASS_TEXT);
    query.setImeOptions(android.view.inputmethod.EditorInfo.IME_ACTION_SEARCH);
    u.add(body, query, 0);
    TextView status =
        u.text("Find a recording, then choose its place in our top ten.", 13, Ui.MUTED);
    u.add(body, status, 12);
    LinearLayout results = u.column();
    Button search = u.button("Search the music catalog", true, null);
    u.add(body, search, 12);
    u.add(body, results, 8);
    AlertDialog dialog =
        new AlertDialog.Builder(this)
            .setTitle("Find our next favorite")
            .setView(u.scroll(body))
            .setNegativeButton("Close", null)
            .create();
    track(dialog);
    dialog.show();
    Runnable submit =
        () -> {
          if (query.length() < 2) {
            status.setText("Enter at least two characters.");
            return;
          }
          hideKeyboard();
          search.setEnabled(false);
          status.setText("Looking for our song…");
          String q = query.getText().toString();
          request(
              () -> api.get("/api/music-search?q=" + URLEncoder.encode(q, "UTF-8")),
              data -> {
                if (!dialog.isShowing()) return;
                search.setEnabled(true);
                results.removeAllViews();
                JSONArray tracks = array(data, "tracks");
                status.setText(
                    tracks.length() == 0
                        ? "No songs found. Try another spelling or artist."
                        : tracks.length() + " recordings found");
                for (int i = 0; i < tracks.length(); i++) {
                  JSONObject t = at(tracks, i);
                  LinearLayout c = u.card(results, Ui.BG);
                  u.add(c, u.title(t.optString("title"), 17), 0);
                  u.add(
                      c,
                      u.text(t.optString("artist") + "\n" + t.optString("album"), 13, Ui.MUTED),
                      6);
                  u.add(
                      c, u.button("Listen ↗", false, () -> openLink(t.optString("trackUrl"))), 10);
                  Button save =
                      u.button(
                          preferred < 0 ? "Set as Song of the Moment ♡" : "Choose for Top 10",
                          true,
                          () -> {
                            dialog.dismiss();
                            if (preferred < 0) confirmMomentSong(t);
                            else chooseSong(t, preferred);
                          });
                  save.setEnabled(writable(music));
                  u.add(c, save, 6);
                  if (preferred >= 0) {
                    Button momentBtn =
                        u.button(
                            "Set as Song of the Moment ♡",
                            false,
                            () -> {
                              dialog.dismiss();
                              confirmMomentSong(t);
                            });
                    momentBtn.setEnabled(writable(music));
                    u.add(c, momentBtn, 6);
                  }
                }
              },
              error -> {
                search.setEnabled(true);
                if (isUnauthorized(error)) expired();
                else status.setText(message(error));
              });
        };
    search.setOnClickListener(v -> submit.run());
    query.setOnEditorActionListener(
        (v, id, event) -> {
          if (id == android.view.inputmethod.EditorInfo.IME_ACTION_SEARCH) {
            submit.run();
            return true;
          }
          return false;
        });
  }

  private void chooseSong(JSONObject song, int preferred) {
    LinearLayout body = u.column();
    body.setPadding(u.dp(20), u.dp(12), u.dp(20), u.dp(16));
    u.add(body, u.title(song.optString("title"), 21), 0);
    u.add(body, u.text(song.optString("artist"), 14, Ui.MUTED), 6);
    u.add(body, u.label("A PLACE IN OUR SOUNDTRACK"), 18);
    String[] spots = new String[10];
    for (int i = 1; i <= 10; i++) {
      JSONObject existing = trackAt(i);
      spots[i - 1] =
          "#" + i + " · " + (existing == null ? "An empty place" : existing.optString("title"));
    }
    Spinner rank = u.spinner(spots, preferred > 0 ? preferred - 1 : 0, Ui.BG, 0x1a6b5cb5);
    u.add(body, rank, 8);
    u.add(body, u.label("A LITTLE NOTE · OPTIONAL"), 16);
    JSONObject existing = preferred > 0 ? trackAt(preferred) : null;
    EditText note =
        u.input(
            "Why this one feels like us",
            existing != null && existing.optLong("trackId") == song.optLong("trackId")
                ? existing.optString("note")
                : "",
            500,
            true);
    u.add(body, note, 10);
    TextView status =
        u.text("Choosing a filled place replaces the song shown above.", 12, Ui.MUTED);
    u.add(body, status, 12);
    JSONObject snapshot = music;
    AlertDialog dialog =
        new AlertDialog.Builder(this)
            .setTitle("Keep this little song")
            .setView(u.scroll(body))
            .setNegativeButton("Cancel", null)
            .setPositiveButton("Save song", null)
            .create();
    track(dialog);
    dialog.show();
    dialog
        .getButton(-1)
        .setOnClickListener(
            v -> {
              int chosen = rank.getSelectedItemPosition() + 1;
              JSONObject previous = null;
              JSONArray tracks = array(snapshot, "tracks");
              for (int i = 0; i < tracks.length(); i++)
                if (at(tracks, i).optInt("rank") == chosen) previous = at(tracks, i);
              JSONObject bodyJson =
                  object(
                      "action",
                      "save",
                      "rank",
                      chosen,
                      "expectedId",
                      previous == null ? null : previous.optString("id"),
                      "trackId",
                      song.optLong("trackId"),
                      "note",
                      note.getText().toString());
              saveMusic(dialog, status, bodyJson);
            });
  }

  private void confirmMomentSong(JSONObject song) {
    LinearLayout body = u.column();
    body.setPadding(u.dp(20), u.dp(12), u.dp(20), u.dp(16));
    u.add(body, u.title(song.optString("title"), 20), 0);
    u.add(body, u.text(song.optString("artist"), 14, Ui.MUTED), 6);
    u.add(body, u.label("A LITTLE NOTE · OPTIONAL"), 14);
    EditText note = u.input("Why this song right now…", "", 240, true);
    u.add(body, note, 8);
    TextView status = u.text("Featured on Home and at the top of Music.", 12, Ui.MUTED);
    u.add(body, status, 10);
    AlertDialog dialog =
        new AlertDialog.Builder(this)
            .setTitle("Song of the Moment")
            .setView(u.scroll(body))
            .setNegativeButton("Cancel", null)
            .setPositiveButton("Set Song ♡", null)
            .create();
    track(dialog);
    dialog.show();
    dialog
        .getButton(-1)
        .setOnClickListener(
            v ->
                saveMusic(
                    dialog,
                    status,
                    object(
                        "action",
                        "setMoment",
                        "trackId",
                        song.optLong("trackId"),
                        "note",
                        note.getText().toString().trim(),
                        "actor",
                        actor())));
  }

  private void clearMomentSong() {
    AlertDialog dialog =
        new AlertDialog.Builder(this)
            .setTitle("Clear Song of the Moment?")
            .setMessage("You can pick a new one anytime.")
            .setNegativeButton("Keep", null)
            .setPositiveButton("Clear", null)
            .create();
    track(dialog);
    dialog.show();
    dialog
        .getButton(-1)
        .setOnClickListener(
            v -> saveMusic(dialog, null, object("action", "clearMoment", "expectedId", null)));
  }

  private void removeSong(JSONObject song) {
    AlertDialog dialog =
        new AlertDialog.Builder(this)
            .setTitle("Make room for our next favorite?")
            .setMessage(
                "Remove “" + song.optString("title") + "” from #" + song.optInt("rank") + "?")
            .setNegativeButton("Keep it", null)
            .setPositiveButton("Remove", null)
            .create();
    track(dialog);
    dialog.show();
    dialog
        .getButton(-1)
        .setOnClickListener(
            v ->
                saveMusic(
                    dialog,
                    null,
                    object(
                        "action",
                        "remove",
                        "rank",
                        song.optInt("rank"),
                        "expectedId",
                        song.optString("id"))));
  }

  private void saveMusic(AlertDialog dialog, TextView status, JSONObject body) {
    if (mutating) return;
    mutating = true;
    dialog.setCancelable(false);
    dialog.getButton(-1).setEnabled(false);
    dialog.getButton(-2).setEnabled(false);
    if (status != null) status.setText("Keeping our little soundtrack…");
    request(
        () -> api.post("/api/music", body),
        data -> {
          music = data;
          mutating = false;
          dialog.dismiss();
          render(true);
          refreshHomeExtras();
          toast(
              data.optBoolean("_pending")
                  ? "Saved on this phone · waiting to sync"
                  : "Our soundtrack is saved ♡");
          updateConnection("");
          refresh(false);
        },
        error -> {
          mutating = false;
          dialog.setCancelable(true);
          dialog.getButton(-2).setEnabled(true);
          if (isUnauthorized(error)) {
            expired();
            return;
          }
          boolean conflict =
              error instanceof ApiClient.ApiError && ((ApiClient.ApiError) error).status == 409;
          dialog.getButton(-1).setEnabled(!conflict);
          if (status != null)
            status.setText(
                message(error)
                    + (conflict
                        ? " Close this window and review the updated list before trying again."
                        : ""));
          else toast(message(error));
          if (conflict) refresh(true);
        });
  }

  // The Home digest should open the actual spinner, not the top of Our days.
  void openDateNight() {
    select(3);
    content.post(() -> {
      if (screen != 3 || isDestroyed()) return;
      View heading = content.findViewWithTag("date-night-heading");
      if (heading == null) return;
      int target = Math.max(0, heading.getTop() - u.dp(12));
      if (motion()) scroll.smoothScrollTo(0, target);
      else scroll.scrollTo(0, target);
      heading.sendAccessibilityEvent(android.view.accessibility.AccessibilityEvent.TYPE_VIEW_FOCUSED);
    });
  }

  private void days() {
    heading(
        "LITTLE PLANS & WISHES",
        "Our little days.",
        "Places to go. Things to try. A little more us.");
    LinearLayout shortcuts = u.row(12);
    String[][] tiles = {
      {"Secret vocab", "Inside jokes & words"},
      {"Since us · letters & little things", "Milestones & Open when…"}
    };
    for (int i = 0; i < 2; i++) {
      final boolean isPersonal = i == 1;
      LinearLayout tile = u.column();
      tile.setPadding(u.dp(16), u.dp(16), u.dp(16), u.dp(16));
      tile.setBackground(u.shape(Color.WHITE, 22, 0x226b5cb5));
      tile.addView(u.label(i == 0 ? "DICTIONARY" : "KEEPSAKES"));
      Button trigger =
          u.button(
              tiles[i][0],
              false,
              () -> book.show(isPersonal));
      trigger.setGravity(Gravity.START | Gravity.CENTER_VERTICAL);
      trigger.setPadding(0, u.dp(6), 0, u.dp(2));
      trigger.setMinHeight(0);
      trigger.setMinimumHeight(0);
      trigger.setBackgroundColor(Color.TRANSPARENT);
      trigger.setTextColor(Ui.INK);
      trigger.setTextSize(15);
      u.add(tile, trigger, 2);
      u.add(tile, u.text(tiles[i][1], 12, Ui.MUTED), 4);
      tile.setOnClickListener(v -> book.show(isPersonal));
      shortcuts.addView(tile, new LinearLayout.LayoutParams(0, -1, 1));
    }
    u.add(content, shortcuts, 16);
    heartCard();
    dateNight.render(this, u, content, api, together, actor(), writable(together), () -> refresh(false));
    LinearLayout top = u.row();
    TextView title = u.title("Our wish list", 20);
    top.addView(title, new LinearLayout.LayoutParams(0, -2, 1));
    Button add = u.pillButton("＋ Add wish", true, () -> editPlan(null, false));
    add.setContentDescription("Add a wish");
    add.setEnabled(writable(together));
    top.addView(add);
    u.add(content, top, 24);
    if (together == null) {
      empty(
          content,
          "Gathering our little plans…",
          "Refresh if our connection needs another moment.");
      return;
    }
    if (!writable(together))
      u.add(
          content,
          u.text("Shared saving is being connected. Our memories are safe.", 13, Ui.MUTED),
          14);
    LinearLayout filters = u.row(3);filters.setBackground(u.shape(Ui.PALE,100,0x146b5cb5));filters.setPadding(u.dp(4),u.dp(4),u.dp(4),u.dp(4));
    String[] choices = {"All", "Still dreaming", "Made memories"};
    for (int i = 0; i < 3; i++) {
      final int pick = i;
      boolean active = filter == i;
      Button segment=u.textButton(choices[i],()->{filter=pick;render(true);});segment.setTextSize(12);Compat.font(segment,R.font.dm_sans,active?700:500);segment.setTextColor(active?0xff6c5ce7:Ui.MUTED);segment.setMinHeight(u.dp(34));segment.setMinimumHeight(u.dp(34));segment.setPadding(u.dp(6),0,u.dp(6),0);segment.setSingleLine(true);segment.setEllipsize(android.text.TextUtils.TruncateAt.END);segment.setBackground(active?u.shape(Color.WHITE,100,0x146b5cb5):null);filters.addView(segment,new LinearLayout.LayoutParams(0,u.dp(34),1));
    }
    u.add(content,filters,18);
    JSONArray plans = array(together, "bucketList");
    int shown = 0;
    for (int i = 0; i < plans.length(); i++) {
      JSONObject item = at(plans, i);
      boolean done = item.optBoolean("completed");
      if (filter == 1 && done || filter == 2 && !done) continue;
      shown++;
      LinearLayout c=u.card(content,Color.WHITE),row=u.row(8),copy=u.column();
      ImageView complete=Glyph.view(this,done?"check.circle":"circle",Ui.PURPLE);complete.setPadding(u.dp(10),u.dp(10),u.dp(10),u.dp(10));complete.setContentDescription("Mark plan complete");complete.setEnabled(writable(together));
      complete.setOnClickListener(v->{if(done)mutatePlan(object("action","toggleItem","id",item.optString("id"),"expectedRevision",item.optString("revision"),"completed",false,"operationId",UUID.randomUUID().toString()),null,null);else editPlan(item,true);});
      row.addView(complete,new LinearLayout.LayoutParams(u.dp(44),u.dp(44)));
      copy.addView(u.title(item.optString("title"),17));if(!item.optString("place").isEmpty())u.add(copy,u.text(item.optString("place"),15,Ui.MUTED),7);row.addView(copy,new LinearLayout.LayoutParams(0,-2,1));
      ImageView more=Glyph.view(this,"more",Ui.PURPLE);more.setPadding(u.dp(9),u.dp(11),u.dp(9),u.dp(11));more.setContentDescription("Wish options");more.setOnClickListener(v->{Ui.Sheet menu=u.sheet("Our little plan",item.optString("title"));menu.item("Edit","","words",false,()->editPlan(item,false));menu.item("Remove","","close",true,()->removePlan(item));if(writable(together)){track(menu);menu.show();}});row.addView(more,new LinearLayout.LayoutParams(u.dp(40),u.dp(44)));u.add(c,row,0);
      if(item.optBoolean("pending"))u.add(c,u.text("Saved on phone · waiting to sync",12,Ui.PURPLE),14);
      if(!item.optString("note").isEmpty())u.add(c,u.text(item.optString("note"),15,Ui.MUTED),14);
      if(!item.isNull("photoId")&&!item.optString("photoId").isEmpty()){
        String path="/api/together-photo?kind=bucket&id="+item.optString("photoId");ImageView photo=u.image(c,"Our memory: "+item.optString("title"),200);images.load(path,photo);photo.setOnClickListener(v->photoViewer(new JSONArray().put(object("src",path,"caption",item.optString("title"))),0));
      }
      u.add(c,u.text(done?"A memory we made ♡":"Still dreaming together",12,Ui.PURPLE),14);
    }
    if (shown == 0)
      empty(
          content,
          filter == 2
              ? "Our first “we did it” is still ahead."
              : "So many days to look forward to.",
          "A place, a silly idea, or simply something you want to do together.");
  }

  private void heartCard() {
    LinearLayout c = u.card(content, Color.WHITE);
    u.add(c, u.title("Thinking of you.", 20), 0);
    u.add(c, u.text("A little heart, from " + person() + " to " + partner() + ".", 17, Ui.MUTED), 8);
    String who = heartSender();
    JSONObject hearts = together == null ? null : together.optJSONObject("hearts");
    JSONObject
        incoming =
            hearts == null ? null : hearts.optJSONObject(who.equals("me") ? "asechka" : "me"),
        own = hearts == null ? null : hearts.optJSONObject(who);
    u.add(
        c,
        u.text(
            incoming == null
                ? "A little heart for " + partner() + ", whenever they cross your mind."
                : partner() + " was thinking of you ♡\n" + date(incoming.optString("sentAt")),
            15,
            Ui.INK),
        14);
    if (own != null)
      u.add(
          c,
          u.text(
              (own.optBoolean("pending") ? "Saved on phone · waiting to send" : "Your last heart")
                  + " · "
                  + date(own.optString("sentAt")),
              12,
              Ui.MUTED),
          10);
    Button send = u.button("♡  Send a heart to " + partner(), true, null);
    send.setOnClickListener(
        v -> {
          if (homeExtras == null)
            homeExtras = new HomeExtras(this, api, destination -> book.show(true), flushHearts);
          homeExtras.send(v);
        });
    send.setEnabled(api.canOpen());
    u.add(c, send, 18);
  }

  private long nextBirthday(int month, int day, long today) {
    return Dates.nextBirthday(month, day, today);
  }

  private void birthdayCard(LinearLayout parent) {
    LinearLayout card = u.card(parent, Ui.BLUE);
    u.add(card, u.label("TWO FAVORITE DAYS"), 0);
    u.add(card, u.title("A little reason to celebrate.", 21), 10);
    long today = Dates.day(Dates.today());
    String[] names = {partner(), person()};
    for (String name : names) {
      boolean asnat = name.equals("Asnat");
      long next = nextBirthday(asnat ? 8 : 1, asnat ? 5 : 25, today);
      long days = next - today;
      LinearLayout row = u.row();
      TextView birthday = u.text(name + " · " + (asnat ? "August 5" : "January 25"), 15, Ui.INK);
      row.addView(birthday, new LinearLayout.LayoutParams(0, -2, 1));
      TextView when =
          u.text(days == 0 ? "Today ♡" : days == 1 ? "Tomorrow" : days + " days", 13, Ui.PURPLE);
      row.addView(when);
      u.add(card, row, 14);
      if (days == 0)
        u.add(
            card,
            u.text(
                "Happy birthday, " + name + "! Here’s to another year of our little universe. ♡",
                15,
                Ui.PURPLE),
            10);
    }
  }

  private void editPlan(JSONObject item, boolean complete) {
    if (!mutating) {
      planEditor = new PlanEditor(item, complete);
      planEditor.show();
    }
  }

  private void removePlan(JSONObject item) {
    AlertDialog dialog =
        new AlertDialog.Builder(this)
            .setTitle("Make room for another wish?")
            .setMessage("Remove “" + item.optString("title") + "” from our list?")
            .setNegativeButton("Keep it", null)
            .setPositiveButton("Remove", null)
            .create();
    track(dialog);
    dialog.show();
    JSONObject change =
        object(
            "action",
            "removeItem",
            "id",
            item.optString("id"),
            "expectedRevision",
            item.optString("revision"),
            "operationId",
            UUID.randomUUID().toString());
    dialog.getButton(-1).setOnClickListener(v -> mutatePlan(change, dialog, null));
  }

  private void mutatePlan(JSONObject change, AlertDialog dialog, TextView status) {
    if (mutating) return;
    mutating = true;
    if (status != null) status.setText("Keeping this little memory for both of us…");
    if (dialog != null) {
      dialog.setCancelable(false);
      dialog.getButton(-1).setEnabled(false);
      dialog.getButton(-2).setEnabled(false);
    } else render(true);
    request(
        () -> api.post("/api/together", change),
        data -> {
          together = data;
          mutating = false;
          if (dialog != null) dialog.dismiss();
          render(true);
          updateConnection("");
          refresh(false);
          toast(
              data.optBoolean("_pending")
                  ? "Saved on this phone · waiting to sync"
                  : change.optString("action").equals("sendHeart")
                      ? "Your little heart is on its way ♡"
                      : "Our little plan is saved ♡");
        },
        error -> {
          mutating = false;
          if (isUnauthorized(error)) {
            expired();
            return;
          }
          boolean conflict =
              error instanceof ApiClient.ApiError && ((ApiClient.ApiError) error).status == 409;
          if (dialog != null) {
            dialog.setCancelable(true);
            dialog.getButton(-2).setEnabled(true);
            dialog.getButton(-1).setEnabled(!conflict);
          }
          if (status != null)
            status.setText(
                message(error)
                    + (conflict
                        ? " Open Saved changes in settings to review your saved edit and the latest"
                            + " website version."
                        : ""));
          else toast(message(error));
          if (conflict) refresh(true);
          else if (dialog == null) render(true);
        });
  }

  private class MemoryEditor {
    boolean photo;
    final JSONObject original;
    final Dialog dialog;
    final EditText text, note, when;
    final ImageView preview;
    final TextView status, quotePreview;
    final Button share;
    final String draftKey;
    String photoCollection;
    Button[] collectionSegments, typeSegments;
    LinearLayout collectionSegWrap, photoActionsRow, draftBanner, emptyPhotoDropzone;
    FrameLayout mediaFrame;
    Button pickBtn, removePhotoBtn;
    TextView eyebrow, composerTitle, typeBadge, captionLabel, noteLabel, photoOverlayBadge, topRemovePhotoBtn, dateDisplay, todayDateChip, charCounter;
    String selectedPhoto, operation = UUID.randomUUID().toString(), fingerprint = "";
    int photoGen;
    boolean photoBusy, committed, hadRestoredDraft;
    final Runnable saveDraft = () -> persistDraft();

    MemoryEditor(boolean photo) {
      this(photo, null);
    }

    MemoryEditor(boolean photo, JSONObject original) {
      this(photo, original, screen == 1 && photoSection.equals("photography") ? "photography" : "memories");
    }

    MemoryEditor(boolean initialPhoto, JSONObject original, String initialCollection) {
      this.photo = initialPhoto;
      this.original = original;
      draftKey =
          "post-draft:"
              + actor()
              + ":"
              + (original == null
                  ? (photo ? (initialCollection.equals("photography") ? "photo:photography" : "photo") : "quote")
                  : original.optString("id", original.optString("editKey")));
      JSONObject savedDraft = api.store.read(draftKey);
      JSONObject draft = savedDraft == null ? (original == null ? new JSONObject() : original) : savedDraft;
      photoCollection = draft.optString("collection", original == null ? initialCollection : original.optString("collection", "memories"));
      if (!photoCollection.equals("photography")) photoCollection = "memories";
      String rawPhoto = draft.optString("photo", "");
      selectedPhoto = rawPhoto.length() > 23 && rawPhoto.startsWith("data:image/") ? rawPhoto : null;
      String initialText = draft.optString(photo ? "caption" : "text");
      if (initialText.isEmpty() && savedDraft != null) initialText = draft.optString(photo ? "text" : "caption");
      String initialNote = draft.optString("note");
      hadRestoredDraft = original == null && savedDraft != null && (selectedPhoto != null || !initialText.trim().isEmpty() || !initialNote.trim().isEmpty());
      LinearLayout shell = u.column();
      shell.setBackgroundColor(Ui.BG);
      u.applyWindowInsets(shell, 0, 0, 0, 0);
      LinearLayout toolbar = u.row(10);
      toolbar.setGravity(Gravity.CENTER_VERTICAL);
      toolbar.setPadding(u.dp(18), u.dp(12), u.dp(18), u.dp(12));
      toolbar.setBackgroundColor(Ui.BG);
      Button close = u.pillButton("Cancel", false, null);
      close.setContentDescription("Close post composer");
      toolbar.addView(close);
      LinearLayout titleStack = u.column();
      titleStack.setGravity(Gravity.CENTER_HORIZONTAL);
      eyebrow = u.label(original == null ? (photo ? "NEW MEMORY" : "NEW QUOTE") : "EDIT POST");
      eyebrow.setTextSize(9);
      eyebrow.setGravity(Gravity.CENTER);
      titleStack.addView(eyebrow);
      composerTitle = u.title(original == null ? (photo ? "New photo" : "New quote") : "Edit post", 18);
      composerTitle.setGravity(Gravity.CENTER);
      titleStack.addView(composerTitle);
      toolbar.addView(titleStack, new LinearLayout.LayoutParams(0, -2, 1));
      share = u.pillButton(original == null ? "Share" : "Save", true, () -> save());
      toolbar.addView(share);
      shell.addView(toolbar);

      LinearLayout body = u.column();
      body.setPadding(u.dp(18), u.dp(6), u.dp(18), u.dp(32));

      // Modern author pill card
      LinearLayout bylineCard = u.row(12);
      bylineCard.setGravity(Gravity.CENTER_VERTICAL);
      bylineCard.setPadding(u.dp(14), u.dp(12), u.dp(14), u.dp(12));
      bylineCard.setBackground(u.shape(Color.WHITE, 20, 0x166b5cb5));
      bylineCard.addView(
          SocialFeed.avatar(MainActivity.this, actor(), 40),
          new LinearLayout.LayoutParams(u.dp(40), u.dp(40)));
      LinearLayout who = u.column();
      who.addView(u.title(person(), 15));
      who.addView(u.text("Our little universe · private to us", 12, Ui.MUTED));
      bylineCard.addView(who, new LinearLayout.LayoutParams(0, -2, 1));
      typeBadge = u.text(photo ? "Photo" : "Quote", 11, Ui.PURPLE);
      Compat.font(typeBadge, R.font.dm_sans, 700);
      typeBadge.setPadding(u.dp(10), u.dp(4), u.dp(10), u.dp(4));
      typeBadge.setBackground(u.shape(Ui.PALE, 100));
      bylineCard.addView(typeBadge);
      u.add(body, bylineCard, 4);

      // Restored draft banner with 1-tap start fresh
      draftBanner = u.row(10);
      draftBanner.setGravity(Gravity.CENTER_VERTICAL);
      draftBanner.setPadding(u.dp(14), u.dp(9), u.dp(12), u.dp(9));
      draftBanner.setBackground(u.shape(Ui.PALE, 16, 0x1c6b5cb5));
      TextView draftMsg = u.text("Saved draft restored", 12, Ui.INK);
      Compat.font(draftMsg, R.font.dm_sans, 600);
      draftBanner.addView(draftMsg, new LinearLayout.LayoutParams(0, -2, 1));
      TextView clearDraftBtn = u.text("Start fresh", 12, 0xff6c5ce7);
      Compat.font(clearDraftBtn, R.font.dm_sans, 700);
      clearDraftBtn.setPadding(u.dp(12), u.dp(6), u.dp(12), u.dp(6));
      clearDraftBtn.setBackground(u.shape(Color.WHITE, 100, 0x226b5cb5));
      clearDraftBtn.setOnClickListener(v -> {
        Motion.haptic(v, false);
        resetDraft();
      });
      draftBanner.addView(clearDraftBtn);
      draftBanner.setVisibility(hadRestoredDraft ? View.VISIBLE : View.GONE);
      u.add(body, draftBanner, 10);

      // Photo / Quote switcher when creating a new post
      if (original == null) {
        LinearLayout typeWrap = u.row(4);
        typeWrap.setPadding(u.dp(4), u.dp(4), u.dp(4), u.dp(4));
        typeWrap.setBackground(u.shape(Ui.PALE, 100, 0x186b5cb5));
        String[] typeNames = {"Photo", "Quote"};
        typeSegments = new Button[2];
        for (int tIdx = 0; tIdx < 2; tIdx++) {
          final boolean wantPhoto = (tIdx == 0);
          Button seg = u.textButton(typeNames[tIdx], () -> {
            if (photo == wantPhoto) return;
            if (!wantPhoto && photoBusy) {
              photoGen++;
              photoBusy = false;
              share.setEnabled(true);
            }
            photo = wantPhoto;
            applyMode();
            persistDraft();
          });
          seg.setTextSize(13);
          Compat.font(seg, R.font.dm_sans, 600);
          seg.setMinHeight(u.dp(38));
          seg.setMinimumHeight(u.dp(38));
          seg.setPadding(u.dp(12), 0, u.dp(12), 0);
          typeSegments[tIdx] = seg;
          typeWrap.addView(seg, new LinearLayout.LayoutParams(0, u.dp(38), 1));
        }
        u.add(body, typeWrap, 12);
      }

      // Modern segmented collection pill switcher
      collectionSegWrap = u.row(4);
      collectionSegWrap.setPadding(u.dp(4), u.dp(4), u.dp(4), u.dp(4));
      collectionSegWrap.setBackground(u.shape(Ui.PALE, 100, 0x186b5cb5));
      String[] segNames = {"Memories", "Photography"};
      String[] segVals = {"memories", "photography"};
      collectionSegments = new Button[2];
      for (int sIdx = 0; sIdx < 2; sIdx++) {
        final int idx = sIdx;
        Button seg = u.textButton(segNames[sIdx], () -> {
          photoCollection = segVals[idx];
          refreshCollectionSegments();
          persistDraft();
        });
        seg.setTextSize(13);
        Compat.font(seg, R.font.dm_sans, 600);
        seg.setMinHeight(u.dp(38));
        seg.setMinimumHeight(u.dp(38));
        seg.setPadding(u.dp(12), 0, u.dp(12), 0);
        collectionSegments[sIdx] = seg;
        collectionSegWrap.addView(seg, new LinearLayout.LayoutParams(0, u.dp(38), 1));
      }
      refreshCollectionSegments();
      collectionSegWrap.setVisibility(photo ? View.VISIBLE : View.GONE);
      u.add(body, collectionSegWrap, 12);

      // Visual preview card (tappable photo dropzone or rounded gradient quote preview)
      mediaFrame = new FrameLayout(MainActivity.this);
      android.graphics.drawable.GradientDrawable mediaBg =
          new android.graphics.drawable.GradientDrawable(
              android.graphics.drawable.GradientDrawable.Orientation.TL_BR,
              new int[] {Ui.PALE, Ui.BLUE});
      mediaBg.setCornerRadius(u.dp(24));
      mediaBg.setStroke(Math.max(1, u.dp(1)), 0x206b5cb5);
      mediaFrame.setBackground(mediaBg);
      mediaFrame.setClipToOutline(true);
      emptyPhotoDropzone = u.column();
      emptyPhotoDropzone.setGravity(Gravity.CENTER);
      emptyPhotoDropzone.setPadding(u.dp(20), u.dp(24), u.dp(20), u.dp(24));
      TextView plusCircle = u.text("+", 24, 0xff6c5ce7);
      Compat.font(plusCircle, R.font.dm_sans, 700);
      plusCircle.setGravity(Gravity.CENTER);
      plusCircle.setBackground(u.shape(Color.WHITE, 100, 0x186b5cb5));
      LinearLayout.LayoutParams plusP = new LinearLayout.LayoutParams(u.dp(54), u.dp(54));
      plusP.gravity = Gravity.CENTER_HORIZONTAL;
      emptyPhotoDropzone.addView(plusCircle, plusP);
      TextView dropTitle = u.title("Tap to choose a photo", 15);
      dropTitle.setGravity(Gravity.CENTER);
      u.add(emptyPhotoDropzone, dropTitle, 12);
      TextView dropSub = u.text("A moment worth keeping close", 12, Ui.MUTED);
      dropSub.setGravity(Gravity.CENTER);
      u.add(emptyPhotoDropzone, dropSub, 4);
      mediaFrame.addView(emptyPhotoDropzone, new FrameLayout.LayoutParams(-1, u.dp(236)));
      preview = new ImageView(MainActivity.this);
      preview.setContentDescription("Post photo preview");
      preview.setScaleType(ImageView.ScaleType.CENTER_CROP);
      preview.setVisibility(View.GONE);
      mediaFrame.addView(preview, new FrameLayout.LayoutParams(-1, u.dp(236)));
      photoOverlayBadge = u.text("Tap to change photo", 12, Color.WHITE);
      Compat.font(photoOverlayBadge, R.font.dm_sans, 600);
      photoOverlayBadge.setPadding(u.dp(14), u.dp(7), u.dp(14), u.dp(7));
      photoOverlayBadge.setBackground(u.shape(0xb31e2640, 100));
      FrameLayout.LayoutParams overlayP = new FrameLayout.LayoutParams(-2, -2, Gravity.BOTTOM | Gravity.CENTER_HORIZONTAL);
      overlayP.bottomMargin = u.dp(14);
      mediaFrame.addView(photoOverlayBadge, overlayP);
      topRemovePhotoBtn = u.text("×", 18, Color.WHITE);
      Compat.font(topRemovePhotoBtn, R.font.dm_sans, 700);
      topRemovePhotoBtn.setGravity(Gravity.CENTER);
      topRemovePhotoBtn.setContentDescription("Remove photo");
      topRemovePhotoBtn.setBackground(u.shape(0xa615131d, 100, 0x4dffffff));
      topRemovePhotoBtn.setOnClickListener(v -> {
        Motion.haptic(v, false);
        clearPhoto();
      });
      FrameLayout.LayoutParams topRemP = new FrameLayout.LayoutParams(u.dp(34), u.dp(34), Gravity.TOP | Gravity.END);
      topRemP.topMargin = u.dp(12);
      topRemP.rightMargin = u.dp(12);
      mediaFrame.addView(topRemovePhotoBtn, topRemP);
      mediaFrame.setVisibility(photo ? View.VISIBLE : View.GONE);
      mediaFrame.setOnClickListener(v -> pick());
      u.add(body, mediaFrame, 12);

      quotePreview = u.quote("Your words, kept close. ♡", 24);
      quotePreview.setGravity(Gravity.CENTER);
      quotePreview.setMinHeight(u.dp(190));
      quotePreview.setPadding(u.dp(24), u.dp(26), u.dp(24), u.dp(26));
      quotePreview.setMaxLines(8);
      android.graphics.drawable.GradientDrawable qBg =
          new android.graphics.drawable.GradientDrawable(
              android.graphics.drawable.GradientDrawable.Orientation.TL_BR,
              new int[] {Ui.PALE, Ui.BLUE});
      qBg.setCornerRadius(u.dp(24));
      qBg.setStroke(Math.max(1, u.dp(1)), 0x1f6b5cb5);
      quotePreview.setBackground(qBg);
      quotePreview.setVisibility(photo ? View.GONE : View.VISIBLE);
      u.add(body, quotePreview, 12);

      photoActionsRow = u.row(10);
      pickBtn = u.pillButton(original == null ? "Choose a photo" : "Choose a different photo", false, () -> pick());
      pickBtn.setMinHeight(u.dp(46));
      photoActionsRow.addView(pickBtn, new LinearLayout.LayoutParams(0, -2, 1));
      removePhotoBtn = u.pillButton("Remove photo", false, () -> clearPhoto());
      removePhotoBtn.setMinHeight(u.dp(46));
      removePhotoBtn.setTextColor(0xffa53452);
      removePhotoBtn.setBackground(u.shape(0xfffff4f8, 100, 0xffe8c4d0));
      removePhotoBtn.setVisibility(selectedPhoto != null ? View.VISIBLE : View.GONE);
      photoActionsRow.addView(removePhotoBtn, new LinearLayout.LayoutParams(-2, -2));
      photoActionsRow.setVisibility(photo ? View.VISIBLE : View.GONE);
      u.add(body, photoActionsRow, 10);

      // Clean white bordered form card
      LinearLayout formCard = u.card(body, Color.WHITE);
      ((LinearLayout.LayoutParams) formCard.getLayoutParams()).topMargin = u.dp(12);
      formCard.setBackground(u.shape(Color.WHITE, 22, 0x166b5cb5));
      formCard.setPadding(u.dp(16), u.dp(16), u.dp(16), u.dp(16));
      LinearLayout captionHead = u.row(8);
      captionHead.setGravity(Gravity.CENTER_VERTICAL);
      captionLabel = u.label(photo ? "CAPTION" : "YOUR WORDS");
      captionHead.addView(captionLabel, new LinearLayout.LayoutParams(0, -2, 1));
      charCounter = u.text("0 / " + (photo ? "1,000" : "10,000"), 11, Ui.MUTED);
      captionHead.addView(charCounter);
      formCard.addView(captionHead);
      text =
          u.input(
              photo ? "Write a caption…" : "Write something from the heart…",
              initialText,
              10000,
              true);
      text.setMinHeight(u.dp(photo ? 100 : 140));
      text.setBackground(u.shape(Ui.BG, 16, 0x186b5cb5));
      u.add(formCard, text, 8);
      noteLabel = u.label("LITTLE NOTE");
      note = u.input("A little note · optional", initialNote, 1000, true);
      note.setBackground(u.shape(Ui.BG, 16, 0x186b5cb5));
      noteLabel.setVisibility(photo ? View.GONE : View.VISIBLE);
      note.setVisibility(photo ? View.GONE : View.VISIBLE);
      u.add(formCard, noteLabel, 14);
      u.add(formCard, note, 6);
      when = u.input("Date", draft.optString("date", Dates.today()), 10, false);
      when.setVisibility(View.GONE);
      formCard.addView(when);
      LinearLayout dateRow = u.row(10);
      dateRow.setGravity(Gravity.CENTER_VERTICAL);
      dateRow.setPadding(u.dp(14), u.dp(12), u.dp(14), u.dp(12));
      dateRow.setBackground(u.shape(Ui.BG, 16, 0x186b5cb5));
      dateRow.addView(Glyph.view(MainActivity.this, "sparkles", Ui.PURPLE), new LinearLayout.LayoutParams(u.dp(17), u.dp(17)));
      LinearLayout dateCopy = u.column();
      dateCopy.addView(u.text("A day to remember", 12, Ui.MUTED));
      dateDisplay = u.title(when.getText().toString(), 14);
      dateCopy.addView(dateDisplay);
      dateRow.addView(dateCopy, new LinearLayout.LayoutParams(0, -2, 1));
      todayDateChip = u.text("Today", 11, 0xff6c5ce7);
      Compat.font(todayDateChip, R.font.dm_sans, 700);
      todayDateChip.setPadding(u.dp(10), u.dp(5), u.dp(10), u.dp(5));
      todayDateChip.setBackground(u.shape(Ui.PALE, 100));
      todayDateChip.setVisibility(when.getText().toString().equals(Dates.today()) ? View.GONE : View.VISIBLE);
      todayDateChip.setOnClickListener(v -> {
        Motion.haptic(v, false);
        String today = Dates.today();
        when.setText(today);
        dateDisplay.setText(today);
        todayDateChip.setVisibility(View.GONE);
        persistDraft();
      });
      dateRow.addView(todayDateChip);
      TextView editDateLbl = u.text("Change", 12, Ui.PURPLE);
      Compat.font(editDateLbl, R.font.dm_sans, 600);
      dateRow.addView(editDateLbl);
      dateRow.setOnClickListener(
          v -> {
            Calendar c = Calendar.getInstance();
            try {
              String[] bits = when.getText().toString().split("-");
              c.set(
                  Integer.parseInt(bits[0]),
                  Integer.parseInt(bits[1]) - 1,
                  Integer.parseInt(bits[2]));
            } catch (Exception ignored) {
            }
            new DatePickerDialog(
                    MainActivity.this,
                    (view, y, m, d) -> {
                      String formatted = String.format(Locale.US, "%04d-%02d-%02d", y, m + 1, d);
                      when.setText(formatted);
                      dateDisplay.setText(formatted);
                      todayDateChip.setVisibility(formatted.equals(Dates.today()) ? View.GONE : View.VISIBLE);
                      persistDraft();
                    },
                    c.get(Calendar.YEAR),
                    c.get(Calendar.MONTH),
                    c.get(Calendar.DAY_OF_MONTH))
                .show();
          });
      u.add(formCard, dateRow, 14);
      status =
          u.text("Saved on your phone first. Shared with both of us when connected.", 12, Ui.MUTED);
      u.add(body, status, 12);
      status.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
      ScrollView scroller = u.scroll(body);
      shell.addView(scroller, new LinearLayout.LayoutParams(-1, 0, 1));
      dialog = u.fullScreenDialog();
      dialog.setContentView(shell);
      close.setOnClickListener(v -> confirmCancel());
      dialog.setOnKeyListener((d, keyCode, event) -> {
        if (keyCode == android.view.KeyEvent.KEYCODE_BACK && event.getAction() == android.view.KeyEvent.ACTION_UP) {
          if (!mutating) confirmCancel();
          return true;
        }
        return false;
      });
      android.text.TextWatcher watcher =
          new android.text.TextWatcher() {
            public void beforeTextChanged(CharSequence s, int a, int c, int f) {}

            public void onTextChanged(CharSequence s, int a, int b, int c) {
              String val = text.getText().toString();
              quotePreview.setText(val.isEmpty() ? "Your words, kept close. ♡" : "“" + val + "”");
              if (charCounter != null) charCounter.setText(val.length() + " / " + (photo ? "1,000" : "10,000"));
              main.removeCallbacks(saveDraft);
              main.postDelayed(saveDraft, 700);
            }

            public void afterTextChanged(android.text.Editable e) {}
          };
      text.addTextChangedListener(watcher);
      note.addTextChangedListener(watcher);
      if (charCounter != null) charCounter.setText(text.length() + " / " + (photo ? "1,000" : "10,000"));
      quotePreview.setText(
          text.length() == 0 ? "Your words, kept close. ♡" : "“" + text.getText() + "”");
      applyMode();
      if (selectedPhoto != null) prepared(selectedPhoto);
      else if (photo && original != null) {
        preview.setVisibility(View.VISIBLE);
        emptyPhotoDropzone.setVisibility(View.GONE);
        images.load(photoSource(original), preview);
      }
    }

    boolean hasUnsavedContent() {
      if (original != null) return false;
      return selectedPhoto != null
          || !text.getText().toString().trim().isEmpty()
          || !note.getText().toString().trim().isEmpty();
    }

    void confirmCancel() {
      if (mutating) return;
      if (!hasUnsavedContent()) {
        photoGen++;
        photoBusy = false;
        if (original == null) {
          committed = true;
          api.store.remove(draftKey);
        }
        dialog.dismiss();
        return;
      }
      new AlertDialog.Builder(MainActivity.this)
          .setTitle("Leave this post?")
          .setMessage("You can discard this draft or save it for later.")
          .setNeutralButton("Keep editing", null)
          .setNegativeButton("Save draft", (d, w) -> {
            photoGen++;
            photoBusy = false;
            persistDraft();
            dialog.dismiss();
          })
          .setPositiveButton("Discard draft", (d, w) -> {
            photoGen++;
            photoBusy = false;
            committed = true;
            api.store.remove(draftKey);
            dialog.dismiss();
          })
          .show();
    }

    void resetDraft() {
      photoGen++;
      photoBusy = false;
      share.setEnabled(true);
      selectedPhoto = null;
      hadRestoredDraft = false;
      if (draftBanner != null) draftBanner.setVisibility(View.GONE);
      preview.setImageDrawable(null);
      text.setText("");
      note.setText("");
      String today = Dates.today();
      when.setText(today);
      dateDisplay.setText(today);
      if (todayDateChip != null) todayDateChip.setVisibility(View.GONE);
      api.store.remove(draftKey);
      applyMode();
      status.setText("Started fresh. Pick a photo or switch to Quote.");
    }

    void applyMode() {
      if (typeSegments != null) {
        for (int i = 0; i < typeSegments.length; i++) {
          boolean active = (i == 0) == photo;
          typeSegments[i].setBackground(u.shape(active ? Color.WHITE : Color.TRANSPARENT, 100));
          typeSegments[i].setTextColor(active ? 0xff6c5ce7 : Ui.MUTED);
          typeSegments[i].setSelected(active);
        }
      }
      boolean hasPhotoVisual = selectedPhoto != null || original != null;
      if (eyebrow != null) eyebrow.setText(original == null ? (photo ? "NEW MEMORY" : "NEW QUOTE") : "EDIT POST");
      if (composerTitle != null) composerTitle.setText(original == null ? (photo ? "New photo" : "New quote") : "Edit post");
      if (typeBadge != null) typeBadge.setText(photo ? "Photo" : "Quote");
      if (collectionSegWrap != null) collectionSegWrap.setVisibility(photo ? View.VISIBLE : View.GONE);
      if (mediaFrame != null) mediaFrame.setVisibility(photo ? View.VISIBLE : View.GONE);
      if (preview != null) preview.setVisibility(photo && hasPhotoVisual ? View.VISIBLE : View.GONE);
      if (emptyPhotoDropzone != null) emptyPhotoDropzone.setVisibility(photo && !hasPhotoVisual ? View.VISIBLE : View.GONE);
      if (photoOverlayBadge != null) {
        photoOverlayBadge.setVisibility(photo && (hasPhotoVisual || photoBusy) ? View.VISIBLE : View.GONE);
        photoOverlayBadge.setText(photoBusy ? "Preparing photo…" : "Tap to change photo");
      }
      if (topRemovePhotoBtn != null) topRemovePhotoBtn.setVisibility(photo && (selectedPhoto != null || photoBusy) ? View.VISIBLE : View.GONE);
      if (photoActionsRow != null) photoActionsRow.setVisibility(photo ? View.VISIBLE : View.GONE);
      if (removePhotoBtn != null) {
        removePhotoBtn.setVisibility(photo && (selectedPhoto != null || photoBusy) ? View.VISIBLE : View.GONE);
        removePhotoBtn.setText(photoBusy ? "Cancel photo" : "Remove photo");
      }
      if (pickBtn != null) pickBtn.setText(!hasPhotoVisual ? "Choose a photo" : "Change photo");
      if (quotePreview != null) quotePreview.setVisibility(photo ? View.GONE : View.VISIBLE);
      if (captionLabel != null) captionLabel.setText(photo ? "CAPTION" : "YOUR WORDS");
      if (text != null) {
        text.setHint(photo ? "Write a caption…" : "Write something from the heart…");
        text.setMinHeight(u.dp(photo ? 100 : 140));
        text.setFilters(new android.text.InputFilter[] {new android.text.InputFilter.LengthFilter(photo ? 1000 : 10000)});
      }
      if (charCounter != null && text != null) charCounter.setText(text.length() + " / " + (photo ? "1,000" : "10,000"));
      if (noteLabel != null) noteLabel.setVisibility(photo ? View.GONE : View.VISIBLE);
      if (note != null) note.setVisibility(photo ? View.GONE : View.VISIBLE);
    }

    void clearPhoto() {
      if (mutating) return;
      photoGen++;
      photoBusy = false;
      share.setEnabled(true);
      selectedPhoto = null;
      if (original != null) images.load(photoSource(original), preview);
      else preview.setImageDrawable(null);
      applyMode();
      status.setText("Photo removed. Pick another picture or switch to Quote.");
      persistDraft();
    }

    void refreshCollectionSegments() {
      if (collectionSegments == null) return;
      String[] segVals = {"memories", "photography"};
      for (int i = 0; i < collectionSegments.length; i++) {
        boolean active = photoCollection.equals(segVals[i]);
        collectionSegments[i].setBackground(u.shape(active ? Color.WHITE : Color.TRANSPARENT, 100));
        collectionSegments[i].setTextColor(active ? 0xff6c5ce7 : Ui.MUTED);
        collectionSegments[i].setSelected(active);
      }
    }

    void pick() {
      if (photoBusy || mutating) return;
      try {
        startActivityForResult(
            new Intent(Intent.ACTION_OPEN_DOCUMENT)
                .addCategory(Intent.CATEGORY_OPENABLE)
                .setType("image/*"),
            121);
      } catch (ActivityNotFoundException e) {
        status.setText("A photo picker isn’t available on this phone.");
      }
    }

    void show() {
      track(dialog);
      dialog.show();
      if (dialog.getWindow() != null) {
        dialog.getWindow().setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE);
        dialog.getWindow().getDecorView().requestApplyInsets();
      }
      dialog.setOnDismissListener(
          d -> {
            main.removeCallbacks(saveDraft);
            photoGen++;
            photoBusy = false;
            if (!committed && (hasUnsavedContent() || original != null)) persistDraft();
            if (activeDialog == dialog) activeDialog = null;
            if (memoryEditor == this) memoryEditor = null;
            if (root != null) render(true);
          });
    }

    void persistDraft() {
      if (committed) return;
      try {
        JSONObject draft =
            object(
                photo ? "caption" : "text",
                text.getText().toString(),
                "note",
                note.getText().toString(),
                "date",
                when.getText().toString());
        if (selectedPhoto != null) draft.put("photo", selectedPhoto);
        if (photo) draft.put("collection", photoCollection);
        api.store.write(draftKey, draft);
      } catch (Exception e) {
        status.setText("Couldn’t save this draft yet. " + message(e));
      }
    }

    void prepared(String encoded) {
      selectedPhoto = encoded;
      photoBusy = false;
      byte[] bytes = android.util.Base64.decode(encoded.substring(23), android.util.Base64.NO_WRAP);
      preview.setImageBitmap(BitmapFactory.decodeByteArray(bytes, 0, bytes.length));
      applyMode();
      Motion.enter(preview, 1);
      share.setEnabled(true);
      status.setText("Your picture is ready ♡");
      persistDraft();
    }

    void save() {
      if (mutating || photoBusy) return;
      String value = text.getText().toString().trim(), day = when.getText().toString();
      try {
        Dates.day(day);
      } catch (Exception e) {
        when.setError("Choose a valid date.");
        return;
      }
      if (!photo && value.isEmpty()) {
        text.setError("Write a little something first.");
        return;
      }
      if (photo && selectedPhoto == null && original == null) {
        status.setText("Choose a picture first.");
        return;
      }
      JSONObject body =
          object(
              "action",
              (original == null ? "add" : "update") + (photo ? "Photo" : "Quote"),
              "date",
              day,
              photo ? "caption" : "text",
              value,
              "note",
              note.getText().toString(),
              "author",
              actor());
      try {
        if (photo) body.put("collection", photoCollection);
        if (photo && selectedPhoto != null) body.put("photo", selectedPhoto);
        if (original != null) {
          body.put("id", original.optString("id", original.optString("editKey")));
          body.put("expectedVersion", original.optString("editVersion"));
        }
        String next = body.toString();
        if (!next.equals(fingerprint)) {
          operation = UUID.randomUUID().toString();
          fingerprint = next;
        }
        body.put("operationId", operation);
      } catch (JSONException e) {
        return;
      }
      mutating = true;
      hideKeyboard();
      share.setEnabled(false);
      dialog.setCancelable(false);
      status.setText("Keeping this little moment…");
      final JSONObject request = body;
      // Show the new words on this phone straight away; the encrypted outbox write and the
      // shared sync happen after the dialog is already gone.
      final JSONObject pristine = memories == null ? null : OfflineStore.copy(memories);
      JSONObject working = pristine == null ? null : OfflineStore.copy(pristine);
      if (working != null) {
        try {
          MemoryProjection.apply(working, request, System.currentTimeMillis());
          memories = working;
        } catch (Exception ignored) {
          working = null;
        }
      }
      final JSONObject projected = working;
      committed = true;
      dialog.dismiss();
      if (projected != null) {
        clearFeedCache(1);
        render(original != null);
        UniverseWidgets.updateAll(MainActivity.this);
        Motion.haptic(root, true);
      }
      work.execute(
          () -> {
            JSONObject saved = null;
            Exception failure = null;
            try {
              api.store.enqueue("/api/memories", request);
              api.store.write(draftKey, new JSONObject());
              saved = api.cached("/memories.json", true);
            } catch (Exception error) {
              failure = error;
            }
            final JSONObject confirmed = saved;
            final Exception problem = failure;
            main.post(
                () -> {
                  mutating = false;
                  if (problem != null) {
                    memories = pristine;
                    clearFeedCache(1);
                    render(false);
                    toast(message(problem));
                    return;
                  }
                  if (confirmed != null) memories = confirmed;
                  if (projected == null) {
                    clearFeedCache(1);
                    render(original != null);
                    UniverseWidgets.updateAll(MainActivity.this);
                    Motion.haptic(root, true);
                  }
                  toast("Saved on your phone · sharing with both of us ♡");
                  socialWrites.execute(
                      () -> {
                        try {
                          api.syncPending();
                        } catch (Exception ignored) {
                        }
                        main.post(
                            () -> {
                              if (homeExtras != null) homeExtras.update();
                              UniverseWidgets.updateAll(MainActivity.this);
                            });
                      });
                  refresh(false);
                });
          });
    }
  }

  private class PlanEditor {
    final JSONObject item;
    final AlertDialog dialog;
    final EditText title, place, note;
    final CheckBox done;
    final Button photo, undo;
    final ImageView preview;
    TextView status;
    String selectedPhoto;
    final String id;
    String operation = UUID.randomUUID().toString();
    String previousRequest = "";
    boolean photoBusy;

    PlanEditor(JSONObject item, boolean complete) {
      this.item = item;
      id = item == null ? UUID.randomUUID().toString() : item.optString("id");
      LinearLayout body = u.column();
      body.setPadding(u.dp(20), u.dp(12), u.dp(20), u.dp(20));
      u.add(body, u.label("OUR LITTLE WISH"), 0);
      title =
          u.input(
              "Watch the stars together…", item == null ? "" : item.optString("title"), 140, false);
      u.add(body, title, 10);
      u.add(body, u.label("A PLACE · OPTIONAL"), 16);
      place =
          u.input(
              "Anywhere feels good with you",
              item == null ? "" : item.optString("place"),
              140,
              false);
      u.add(body, place, 10);
      u.add(body, u.label("A LITTLE NOTE · OPTIONAL"), 16);
      note =
          u.input(
              "The details we don’t want to forget",
              item == null ? "" : item.optString("note"),
              1000,
              true);
      u.add(body, note, 10);
      done = new CheckBox(MainActivity.this);
      done.setText("We did it. Make this one a memory. ♡");
      done.setTextColor(Ui.INK);
      done.setChecked(complete || item != null && item.optBoolean("completed"));
      u.add(body, done, 14);
      photo =
          u.button(
              "＋  Choose a memory photo",
              false,
              () -> {
                if (photoBusy || mutating) return;
                Intent picker = new Intent(Intent.ACTION_OPEN_DOCUMENT);
                picker.addCategory(Intent.CATEGORY_OPENABLE);
                picker.setType("image/*");
                picker.putExtra(
                    Intent.EXTRA_MIME_TYPES,
                    new String[] {"image/jpeg", "image/png", "image/webp"});
                try {
                  startActivityForResult(picker, 120);
                } catch (ActivityNotFoundException e) {
                  status.setText("A photo picker isn’t available on this phone.");
                }
              });
      u.add(body, photo, 10);
      preview = u.image(body, "Photo for this little memory", 170);
      undo =
          u.button(
              "Undo new photo",
              false,
              () -> {
                selectedPhoto = null;
                update();
              });
      u.add(body, undo, 6);
      status = u.text("", 13, Ui.MUTED);
      status.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
      u.add(body, status, 12);
      dialog =
          new AlertDialog.Builder(MainActivity.this)
              .setTitle(item == null ? "Add a little wish" : "Our little plan")
              .setView(u.scroll(body))
              .setNegativeButton("Cancel", null)
              .setPositiveButton("Save our wish", null)
              .create();
      done.setOnCheckedChangeListener((b, checked) -> update());
    }

    void show() {
      track(dialog);
      dialog.setOnDismissListener(
          d -> {
            if (activeDialog == dialog) activeDialog = null;
            if (planEditor == this) planEditor = null;
            if (root != null && screen != 4 && !isFinishing() && !isDestroyed()) render(true);
          });
      dialog.show();
      dialog.getWindow().setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE);
      dialog.getButton(-1).setOnClickListener(v -> save());
      update();
    }

    void update() {
      Motion.layout((ViewGroup) preview.getParent());
      boolean checked = done.isChecked();
      photo.setVisibility(checked ? View.VISIBLE : View.GONE);
      String old =
          item != null && !item.isNull("photoId")
              ? "/api/together-photo?kind=bucket&id=" + item.optString("photoId")
              : "";
      preview.setVisibility(
          checked && (selectedPhoto != null || !old.isEmpty()) ? View.VISIBLE : View.GONE);
      undo.setVisibility(checked && selectedPhoto != null ? View.VISIBLE : View.GONE);
      if (selectedPhoto != null) {
        byte[] bytes =
            android.util.Base64.decode(selectedPhoto.substring(23), android.util.Base64.NO_WRAP);
        preview.setImageBitmap(BitmapFactory.decodeByteArray(bytes, 0, bytes.length));
      } else if (!old.isEmpty()) images.load(old, preview);
      if (dialog.isShowing())
        dialog.getButton(-1).setText(checked ? "Save our memory" : "Save our wish");
    }

    void save() {
      if (photoBusy || mutating) return;
      if (title.getText().toString().trim().isEmpty()) {
        title.setError("Give our little wish a title.");
        return;
      }
      JSONObject change =
          object(
              "action",
              "saveItem",
              "id",
              id,
              "expectedRevision",
              item == null ? null : item.optString("revision"),
              "operationId",
              operation,
              "title",
              title.getText().toString(),
              "place",
              place.getText().toString(),
              "note",
              note.getText().toString(),
              "completed",
              done.isChecked());
      if (selectedPhoto != null && done.isChecked())
        try {
          change.put("photo", selectedPhoto);
        } catch (JSONException ignored) {
        }
      try {
        change.remove("operationId");
        String fingerprint = change.toString();
        if (!fingerprint.equals(previousRequest)) {
          operation = UUID.randomUUID().toString();
          previousRequest = fingerprint;
        }
        change.put("operationId", operation);
      } catch (JSONException ignored) {
      }
      mutatePlan(change, dialog, status);
    }
  }

  @Override
  protected void onActivityResult(int request, int result, Intent data) {
    super.onActivityResult(request, result, data);
    if (book != null && book.photoResult(request, result, data)) return;
    if (request == 481) {
      waitingForPhoneLock = false;
      if (result == RESULT_OK && entryGate != null) openDoor();
      return;
    }
    if (request == 121
        && result == RESULT_OK
        && data != null
        && data.getData() != null
        && memoryEditor != null
        && memoryEditor.dialog.isShowing()) {
      MemoryEditor editor = memoryEditor;
      final int gen = ++editor.photoGen;
      editor.photoBusy = true;
      editor.applyMode();
      editor.status.setText("Making a little copy of your picture…");
      editor.share.setEnabled(false);
      Uri uri = data.getData();
      work.execute(
          () -> {
            try {
              String encoded = compressPhoto(uri);
              main.post(
                  () -> {
                    if (memoryEditor == editor && editor.dialog.isShowing() && editor.photoGen == gen)
                      editor.prepared(encoded);
                  });
            } catch (Exception error) {
              main.post(
                  () -> {
                    if (memoryEditor == editor && editor.dialog.isShowing() && editor.photoGen == gen) {
                      editor.photoBusy = false;
                      editor.applyMode();
                      editor.share.setEnabled(true);
                      editor.status.setText(
                          "This picture couldn’t be prepared. Try another photo.");
                    }
                  });
            }
          });
    }
    if (request == 120
        && result == RESULT_OK
        && data != null
        && data.getData() != null
        && planEditor != null) {
      PlanEditor editor = planEditor;
      editor.photoBusy = true;
      editor.status.setText("Getting your picture ready…");
      editor.dialog.getButton(-1).setEnabled(false);
      Uri uri = data.getData();
      work.execute(
          () -> {
            try {
              String encoded = compressPhoto(uri);
              main.post(
                  () -> {
                    if (planEditor == editor && editor.dialog.isShowing()) {
                      editor.selectedPhoto = encoded;
                      editor.photoBusy = false;
                      editor.dialog.getButton(-1).setEnabled(true);
                      editor.status.setText("Your picture is ready to keep with this memory ♡");
                      editor.update();
                    }
                  });
            } catch (Exception e) {
              main.post(
                  () -> {
                    if (planEditor == editor) {
                      editor.photoBusy = false;
                      editor.dialog.getButton(-1).setEnabled(true);
                      editor.status.setText(
                          "This picture couldn’t be prepared. Try a smaller JPG, PNG, or WebP"
                              + " photo.");
                    }
                  });
            }
          });
    }
    if (request == 122 && result == RESULT_OK && data != null && data.getData() != null) {
      final int target = widgetBgTarget;
      final Runnable cb = widgetBgCallback;
      final Uri uri = data.getData();
      Toast.makeText(this, "Preparing widget background…", Toast.LENGTH_SHORT).show();
      work.execute(
          () -> {
            try {
              boolean saved = UniverseWidgets.saveBackground(this, uri, target);
              main.post(
                  () -> {
                    if (saved) {
                      String msg =
                          target < 0
                              ? "Background photo set for all widgets ♡"
                              : "Background photo set for “" + UniverseWidgets.TITLES[target] + "” ♡";
                      Toast.makeText(this, msg, Toast.LENGTH_SHORT).show();
                      if (cb != null) cb.run();
                      work.execute(
                          () -> UniverseWidgets.uploadBackground(this, api, target));
                    } else {
                      Toast.makeText(this, "Couldn’t read that photo. Try another.", Toast.LENGTH_SHORT).show();
                    }
                  });
            } catch (Exception e) {
              main.post(
                  () ->
                      Toast.makeText(
                              this,
                              "This picture couldn’t be prepared. Try another photo.",
                              Toast.LENGTH_SHORT)
                          .show());
            }
          });
    }
  }

  private String compressPhoto(Uri uri) throws Exception {
    android.content.res.AssetFileDescriptor descriptor =
        getContentResolver().openAssetFileDescriptor(uri, "r");
    if (descriptor == null) throw new IOException();
    try {
      if (descriptor.getLength() > 25000000) throw new IOException();
    } finally {
      descriptor.close();
    }
    Bitmap bitmap = Photos.decode(this, uri);
    Bitmap flat =
        Bitmap.createBitmap(bitmap.getWidth(), bitmap.getHeight(), Bitmap.Config.ARGB_8888);
    Canvas canvas = new Canvas(flat);
    canvas.drawColor(Color.WHITE);
    canvas.drawBitmap(bitmap, 0, 0, null);
    bitmap.recycle();
    try {
      for (int shrink = 0; shrink < 4; shrink++) {
        for (int quality = 86; quality >= 38; quality -= 8) {
          ByteArrayOutputStream out = new ByteArrayOutputStream();
          flat.compress(Bitmap.CompressFormat.JPEG, quality, out);
          if (out.size() <= 310000)
            return "data:image/jpeg;base64,"
                + android.util.Base64.encodeToString(
                    out.toByteArray(), android.util.Base64.NO_WRAP);
        }
        Bitmap small =
            Bitmap.createScaledBitmap(
                flat,
                Math.max(1, (int) (flat.getWidth() * .7f)),
                Math.max(1, (int) (flat.getHeight() * .7f)),
                true);
        flat.recycle();
        flat = small;
      }
      throw new IOException();
    } finally {
      flat.recycle();
    }
  }

  private LinearLayout translationOutput;
  private TextView translatorStatus;
  private Button translateButton;
  private boolean translationBusy, translatorReady;

  private void words() {
    heading(
        "BETWEEN OUR LANGUAGES",
        "Our words.",
        "Written by " + person() + ", for " + partner() + ". The language roles are set for you.");
    LinearLayout c = u.card(content, Color.WHITE);
    String[] sources = {
      "Detect the language", "English", "Egyptian Arabic", "Russian", "Hebrew", "French", "Spanish"
    };
    Spinner source = u.spinner(sources, sourceChoice);
    u.add(c, u.label("YOUR MESSAGE"), 0);
    EditText input = u.input("A little message, a favorite phrase…", wordDraft, 1500, true);
    input.setTextDirection(View.TEXT_DIRECTION_FIRST_STRONG);
    input.setMinimumHeight(u.dp(135));
    input.setBackground(u.shape(Ui.BG, 16, 0x1e6b5cb5));
    input.setPadding(u.dp(14), u.dp(12), u.dp(14), u.dp(12));
    u.add(c, input, 8);
    TextView counter = u.text(wordDraft.length() + " / 1,500", 12, Ui.MUTED);
    counter.setGravity(Gravity.END);
    u.add(c, counter, 6);
    int pickerLabelWidth =
        Math.max(u.dp(64), Math.round(64 * getResources().getDisplayMetrics().scaledDensity));
    LinearLayout sourceRow = u.row(8);
    sourceRow.setGravity(Gravity.CENTER_VERTICAL);
    sourceRow.setMinimumHeight(u.dp(50));
    sourceRow.setPadding(u.dp(14), u.dp(3), u.dp(10), u.dp(3));
    sourceRow.setBackground(u.shape(Ui.BG, 14, 0x186b5cb5));
    TextView sourceLabel = u.text("Source", 15, Ui.INK);
    Compat.font(sourceLabel, R.font.dm_sans, 600);
    sourceLabel.setSingleLine(true);
    sourceLabel.setIncludeFontPadding(false);
    sourceLabel.setMinimumHeight(u.dp(44));
    sourceLabel.setGravity(Gravity.CENTER_VERTICAL | Gravity.START);
    sourceLabel.setMinWidth(pickerLabelWidth);
    sourceRow.addView(sourceLabel, new LinearLayout.LayoutParams(pickerLabelWidth, -2));
    sourceRow.addView(source, new LinearLayout.LayoutParams(0, -2, 1));
    u.add(c, sourceRow, 12);
    Spinner tone =
        u.spinner(
            new String[] {"Natural & everyday", "A little sweeter", "Soft & poetic"}, toneChoice);
    LinearLayout toneRow = u.row(8);
    toneRow.setGravity(Gravity.CENTER_VERTICAL);
    toneRow.setMinimumHeight(u.dp(50));
    toneRow.setPadding(u.dp(14), u.dp(3), u.dp(10), u.dp(3));
    toneRow.setBackground(u.shape(Ui.BG, 14, 0x186b5cb5));
    TextView toneLabel = u.text("Tone", 15, Ui.INK);
    Compat.font(toneLabel, R.font.dm_sans, 600);
    toneLabel.setSingleLine(true);
    toneLabel.setIncludeFontPadding(false);
    toneLabel.setMinimumHeight(u.dp(44));
    toneLabel.setGravity(Gravity.CENTER_VERTICAL | Gravity.START);
    toneLabel.setMinWidth(pickerLabelWidth);
    toneRow.addView(toneLabel, new LinearLayout.LayoutParams(pickerLabelWidth, -2));
    toneRow.addView(tone, new LinearLayout.LayoutParams(0, -2, 1));
    u.add(c, toneRow, 10);
    u.add(c, u.label("TARGET LANGUAGES"), 16);
    Switch[] targets = new Switch[5];
    for (int i = 0; i < 5; i++) {
      final int index = i;
      targets[i] = new Switch(this);
      targets[i].setMinimumHeight(u.dp(46));
      targets[i].setGravity(Gravity.CENTER_VERTICAL);
      targets[i].setIncludeFontPadding(false);
      targets[i].setPadding(u.dp(14), u.dp(6), u.dp(12), u.dp(6));
      targets[i].setBackground(u.shape(Ui.BG, 12, 0x146b5cb5));
      targets[i].setSplitTrack(false);
      targets[i].setThumbTintList(android.content.res.ColorStateList.valueOf(Color.WHITE));
      targets[i].setTrackTintList(
          new android.content.res.ColorStateList(
              new int[][] {new int[] {android.R.attr.state_checked}, new int[] {}},
              new int[] {Ui.PURPLE, 0xffd0d5e4}));
      targets[i].setText(languageNames[i]);
      targets[i].setTextSize(15);
      Compat.font(targets[i], R.font.dm_sans, 500);
      targets[i].setTextColor(Ui.INK);
      targets[i].setChecked(targetChoices[i]);
      targets[i].setOnCheckedChangeListener(
          (v, checked) -> {
            targetChoices[index] = checked;
            draftChanged();
          });
      u.add(c, targets[i], 6);
    }
    applyProfile();
    input.addTextChangedListener(
        new android.text.TextWatcher() {
          public void beforeTextChanged(CharSequence s, int start, int count, int after) {}

          public void onTextChanged(CharSequence s, int start, int before, int count) {
            wordDraft = s.toString();
            draftChanged();
            counter.setText(s.length() + " / 1,500");
          }

          public void afterTextChanged(android.text.Editable e) {}
        });
    listen(source, value -> sourceChoice = value);
    listen(tone, value -> toneChoice = value);
    translateButton =
        u.button(
            translationBusy ? "Finding the right words…" : "Translate our words  →", true, null);
    translateButton.setEnabled(translatorReady && !translationBusy);
    u.add(c, translateButton, 18);
    translatorStatus = u.text("Opening our little phrasebook…", 13, Ui.MUTED);
    translatorStatus.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
    u.add(c, translatorStatus, 12);
    LinearLayout helperBtns = u.row(8);
    Button checkBtn = u.textButton("Check the connection", this::checkTranslator);
    checkBtn.setTextSize(13);
    checkBtn.setPadding(u.dp(10), u.dp(8), u.dp(10), u.dp(8));
    Button savedBtn = u.textButton("Saved translations", this::translationHistory);
    savedBtn.setTextSize(13);
    savedBtn.setPadding(u.dp(10), u.dp(8), u.dp(10), u.dp(8));
    helperBtns.addView(checkBtn, new LinearLayout.LayoutParams(0, -1, 1));
    helperBtns.addView(savedBtn, new LinearLayout.LayoutParams(0, -1, 1));
    u.add(c, helperBtns, 10);
    u.add(
        content,
        u.text(
            "When you translate, your text goes to Google’s Gemini service. Its free service may"
                + " use it to improve products. Translations and drafts are saved privately on this"
                + " phone for offline use.",
            12,
            Ui.MUTED),
        16);
    LinearLayout output = u.column();
    translationOutput = output;
    u.add(content, output, 4);
    showTranslations(output);
    translateButton.setOnClickListener(
        v -> {
          JSONArray chosen = new JSONArray();
          for (int i = 0; i < 5; i++) if (targets[i].isChecked()) chosen.put(languageIds[i]);
          if (input.getText().toString().trim().isEmpty() || chosen.length() == 0) {
            translatorStatus.setText("Write a little message and choose at least one language.");
            return;
          }
          hideKeyboard();
          String[] sourceIds = {"auto", "en", "ar-EG", "ru", "he", "fr", "es"},
              tones = {"natural", "sweet", "poetic"},
              speakers = {"male", "female", "neutral"},
              recipients = {"female", "male", "neutral"};
          JSONObject body =
              object(
                  "text",
                  input.getText().toString(),
                  "source",
                  sourceIds[source.getSelectedItemPosition()],
                  "targets",
                  chosen,
                  "tone",
                  tones[tone.getSelectedItemPosition()],
                  "speaker",
                  speakers[speakerChoice],
                  "recipient",
                  recipients[recipientChoice]);
          translationBusy = true;
          translateButton.setEnabled(false);
          translateButton.setText("Finding the right words…");
          translatorStatus.setText("Giving your words a little care…");
          request(
              () -> api.post("/api/translation", body),
              data -> {
                translations = data;
                try {
                  api.store.write("last-translation:" + person(), data);
                } catch (IOException error) {
                  toast(error.getMessage());
                }
                translationBusy = false;
                if (screen == 4) {
                  showTranslations(translationOutput);
                  translateButton.setEnabled(translatorReady);
                  translateButton.setText("Translate our words  →");
                  translatorStatus.setText("Same thought, a few new ways to say it ♡");
                }
              },
              error -> {
                translationBusy = false;
                if (isUnauthorized(error)) {
                  expired();
                  return;
                }
                if (screen == 4) {
                  translateButton.setEnabled(translatorReady);
                  translateButton.setText("Translate our words  →");
                  translatorStatus.setText(message(error));
                }
              });
        });
  }

  private void listen(Spinner spinner, Consumer<Integer> action) {
    spinner.setOnItemSelectedListener(
        new AdapterView.OnItemSelectedListener() {
          public void onNothingSelected(AdapterView<?> p) {}

          public void onItemSelected(AdapterView<?> p, View v, int position, long id) {
            action.accept(position);
            draftChanged();
          }
        });
  }

  private void checkTranslator() {
    if (screen != 4) return;
    if (!api.connected() || !api.signedIn()) {
      translatorReady = true;
      if (translatorStatus != null) {
        translatorStatus.setText(
            "Offline · open saved translations, or repeat a saved translation. New translations"
                + " need internet.");
        translateButton.setEnabled(!translationBusy);
      }
      return;
    }
    request(
        () -> api.get("/api/translation"),
        data -> {
          translatorReady = data.optBoolean("ready");
          if (screen == 4 && translatorStatus != null) {
            translatorStatus.setText(
                translatorReady
                    ? "Ready for a little message. Arabic here is always Egyptian ♡"
                    : data.optString("message", "Our translator needs a moment."));
            translateButton.setEnabled(translatorReady && !translationBusy);
          }
        },
        error -> {
          if (isUnauthorized(error)) {
            expired();
            return;
          }
          translatorReady = false;
          if (screen == 4 && translatorStatus != null) {
            translatorStatus.setText(message(error));
            translateButton.setEnabled(false);
          }
        });
  }

  private void translationHistory() {
    TranslatorTab.openHistory(
        this,
        api.store,
        selected -> {
          translations = selected;
          if (translationOutput != null) showTranslations(translationOutput);
        },
        this::toast);
  }

  private void showTranslations(LinearLayout output) {
    TranslatorTab.renderResults(
        this,
        u,
        output,
        translations,
        languageIds,
        languageNames,
        () -> empty(
            output,
            "A thought worth understanding.",
            "Write your words above. We’ll find a natural way to say them."),
        this::toast);
  }

  private void track(Dialog dialog) {
    String before = visibleData();
    activeDialog = dialog;
    dialog.setOnShowListener(
        d -> {
          if (!(dialog instanceof Ui.Sheet)) raiseHearts();
          if (dialog.getWindow() != null) {
            View decor = dialog.getWindow().getDecorView();
            Motion.install(decor);
            Motion.enter(decor, 1);
          }
        });
    dialog.setOnDismissListener(
        d -> {
          if (activeDialog == dialog) {
            activeDialog = null;
            if (root != null
                && screen != 4
                && !isFinishing()
                && !isDestroyed()
                && !before.equals(visibleData())) render(true);
          }
        });
  }
}
