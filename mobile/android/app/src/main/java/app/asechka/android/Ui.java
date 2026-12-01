package app.asechka.android;

import android.app.*;
import android.content.*;
import android.content.res.ColorStateList;
import android.graphics.*;
import android.graphics.drawable.*;
import android.text.InputFilter;
import android.view.*;
import android.widget.*;

final class Ui {
  interface ToggleChange { void set(boolean checked); }
  static final int INK = Color.rgb(38, 52, 81),
      MUTED = Color.rgb(100, 112, 139),
      PURPLE = Color.rgb(107, 92, 181),
      PRIMARY = Color.rgb(107, 92, 181);
  static final int BG = Color.rgb(247, 249, 255),
      PALE = Color.rgb(238, 235, 248),
      BLUE = Color.rgb(234, 241, 252),
      LINE = Color.rgb(217, 225, 240);
  final Context c;

  Ui(Context c) {
    this.c = c;
  }

  static void dismissKeyboardOnOutsideTap(Context c, Window window, MotionEvent ev, View fallbackFocus) {
    if (ev == null || ev.getAction() != MotionEvent.ACTION_DOWN || window == null) return;
    View focused = window.getCurrentFocus();
    if (focused instanceof EditText) {
      Rect outRect = new Rect();
      focused.getGlobalVisibleRect(outRect);
      if (!outRect.contains((int) ev.getRawX(), (int) ev.getRawY())) {
        android.view.inputmethod.InputMethodManager imm =
            (android.view.inputmethod.InputMethodManager) c.getSystemService(Context.INPUT_METHOD_SERVICE);
        if (imm != null) imm.hideSoftInputFromWindow(focused.getWindowToken(), 0);
        focused.clearFocus();
        if (fallbackFocus != null) {
          fallbackFocus.setFocusableInTouchMode(true);
          fallbackFocus.requestFocus();
        }
      }
    }
  }

  Sheet sheet(String title, String subtitle) {
    return new Sheet(title, subtitle);
  }

  final class Sheet extends Dialog {
    final LinearLayout panel, items;
    boolean closing;

    Sheet(String title, String subtitle) {
      super(c);
      requestWindowFeature(Window.FEATURE_NO_TITLE);
      panel =
          new LinearLayout(c) {
            protected void onMeasure(int width, int height) {
              super.onMeasure(
                  width,
                  View.MeasureSpec.makeMeasureSpec(
                      (int) (c.getResources().getDisplayMetrics().heightPixels * .88f),
                      View.MeasureSpec.AT_MOST));
            }
          };
      panel.setOrientation(LinearLayout.VERTICAL);
      panel.setPadding(dp(16), dp(10), dp(16), dp(14));
      panel.setBackground(topRoundedShape(BG, 28, 0x226b5cb5));
      panel.setClipToOutline(true);
      View handle = new View(c);
      handle.setBackground(shape(0xffc8c8db, 3));
      LinearLayout.LayoutParams hp = new LinearLayout.LayoutParams(dp(38), dp(4));
      hp.gravity = Gravity.CENTER;
      hp.bottomMargin = dp(14);
      panel.addView(handle, hp);
      LinearLayout heading = row(8);
      heading.setPadding(dp(6), 0, dp(2), dp(6));
      LinearLayout titleBox = column();
      TextView sheetTitle = Ui.this.title(title, 18);
      titleBox.addView(sheetTitle);
      if (!subtitle.isEmpty()) {
        TextView help = text(subtitle, 13, MUTED);
        help.setLineSpacing(dp(2), 1f);
        add(titleBox, help, 3);
      }
      heading.addView(titleBox, new LinearLayout.LayoutParams(0, -2, 1));
      Button close = pillButton("Done", false, this::dismiss);
      heading.addView(close);
      panel.addView(heading);
      items = column();
      items.setPadding(0, dp(4), 0, dp(6));
      ScrollView scroller = scroll(items);
      scroller.setFillViewport(false);
      panel.addView(scroller, new LinearLayout.LayoutParams(-1, -2));
      panel.setClickable(true);
      FrameLayout backdrop = new FrameLayout(c);
      backdrop.setOnClickListener(v -> dismiss());
      FrameLayout.LayoutParams bp =
          new FrameLayout.LayoutParams(
              Math.min(c.getResources().getDisplayMetrics().widthPixels, dp(560)),
              -2,
              Gravity.BOTTOM | Gravity.CENTER_HORIZONTAL);
      backdrop.addView(panel, bp);
      setContentView(backdrop);
      setCanceledOnTouchOutside(true);
    }

    @Override
    public boolean dispatchTouchEvent(MotionEvent ev) {
      dismissKeyboardOnOutsideTap(c, getWindow(), ev, panel);
      return super.dispatchTouchEvent(ev);
    }

    Sheet section(String title){TextView label=Ui.this.label(title);label.setPadding(dp(10),dp(16),dp(10),dp(2));add(items,label,0);return this;}
    Sheet toggle(String title,boolean checked,ToggleChange change){
      Switch toggle=new Switch(c);toggle.setText(title);toggle.setTextSize(15);toggle.setTextColor(INK);toggle.setGravity(Gravity.CENTER_VERTICAL);toggle.setIncludeFontPadding(false);Compat.font(toggle,R.font.dm_sans,500);toggle.setPadding(dp(16),dp(10),dp(16),dp(10));toggle.setMinimumHeight(dp(54));toggle.setBackground(shape(Color.WHITE,18,0x1a6b5cb5));toggle.setSplitTrack(false);toggle.setThumbTintList(ColorStateList.valueOf(Color.WHITE));toggle.setTrackTintList(new ColorStateList(new int[][]{new int[]{android.R.attr.state_checked},new int[]{}},new int[]{PURPLE,0xffd0d5e4}));toggle.setChecked(checked);toggle.setOnCheckedChangeListener((v,on)->change.set(on));add(items,toggle,8);return this;
    }

    Sheet note(String text) {
      TextView note = Ui.this.text(text, 14, INK);
      note.setLineSpacing(dp(3), 1f);
      note.setPadding(dp(16), dp(14), dp(16), dp(14));
      note.setBackground(shape(Color.WHITE, 18, 0x1a6b5cb5));
      add(items, note, 8);
      return this;
    }

    Sheet item(String title, String detail, String icon, boolean destructive, Runnable action) {
      LinearLayout row = Ui.this.row(13);
      row.setPadding(dp(14), dp(12), dp(14), dp(12));
      row.setMinimumHeight(dp(66));
      String glyph;
      switch(icon){
        case "♡":case "♥":glyph="heart";break;
        case "↻":glyph="refresh";break;
        case "↗":glyph="arrow.up.right";break;
        case "✦":case "✧":glyph="sparkles";break;
        case "∞":glyph="infinity";break;
        case "⌑":glyph="vault";break;
        case "❞":glyph="quote";break;
        case "＋":case "+":glyph="plus";break;
        case "◉":glyph="camera";break;
        default:glyph=icon;
      }
      FrameLayout iconBox = new FrameLayout(c);
      iconBox.setBackground(shape(destructive ? 0x16a64e6b : PALE, 13, destructive ? 0x26a64e6b : 0x186b5cb5));
      ImageView symbol=Glyph.view(c,glyph,destructive?0xffa64e6b:PURPLE);
      FrameLayout.LayoutParams sp = new FrameLayout.LayoutParams(dp(20), dp(20));
      sp.gravity = Gravity.CENTER;
      iconBox.addView(symbol, sp);
      row.addView(iconBox, new LinearLayout.LayoutParams(dp(40), dp(40)));
      LinearLayout copy = column();
      TextView name = Ui.this.title(title, 15);
      name.setTextColor(destructive ? 0xffa64e6b : INK);
      copy.addView(name);
      if (!detail.isEmpty()) add(copy, text(detail, 12, MUTED), 3);
      row.addView(copy, new LinearLayout.LayoutParams(0, -2, 1));
      row.addView(Glyph.view(c,"chevron",MUTED),new LinearLayout.LayoutParams(dp(10),dp(16)));
      row.setBackground(
          new RippleDrawable(ColorStateList.valueOf(0x226b5cb5), shape(Color.WHITE, 20, 0x1a6b5cb5), null));
      row.setContentDescription(title + (detail.isEmpty() ? "" : ". " + detail));
      row.setOnClickListener(
          v -> {
            dismiss();
            panel.postDelayed(action, Motion.enabled(c) ? 180 : 0);
          });
      add(items, row, 8);
      return this;
    }

    public void show() {
      if (c instanceof Activity && (((Activity) c).isFinishing() || ((Activity) c).isDestroyed())) return;
      try { super.show(); } catch (Exception ignored) { return; }
      if (c instanceof MainActivity) ((MainActivity) c).raiseHearts();
      Window w = getWindow();
      if (w == null) return;
      configureDialogWindow(w, true, BG, true);
      w.addFlags(WindowManager.LayoutParams.FLAG_DIM_BEHIND);
      w.setLayout(-1, -1);
      WindowManager.LayoutParams p = w.getAttributes();
      p.dimAmount = .32f;
      p.gravity = Gravity.BOTTOM;
      w.setAttributes(p);
      View rootView = (View) panel.getParent();
      rootView.setOnApplyWindowInsetsListener(
          (v, insets) -> {
            int bottom = bottomInset(insets);
            panel.setPadding(dp(16), dp(10), dp(16), dp(14) + bottom);
            return insets;
          });
      rootView.requestApplyInsets();
      Motion.install(panel);
      if (Motion.enabled(c)) {
        panel.setTranslationY(dp(56));
        panel.setAlpha(0);
        panel
            .animate()
            .translationY(0)
            .alpha(1)
            .withLayer()
            .setDuration(240)
            .setInterpolator(Motion.SPRING_OUT)
            .start();
      }
    }

    private void safeSuperDismiss() {
      try {
        if (c instanceof Activity && (((Activity) c).isFinishing() || ((Activity) c).isDestroyed())) return;
        if (isShowing()) Sheet.super.dismiss();
      } catch (Exception ignored) {}
    }

    public void dismiss() {
      if (closing) return;
      closing = true;
      if (isShowing() && Motion.enabled(c)) {
        panel
            .animate()
            .translationY(dp(48))
            .alpha(0)
            .withLayer()
            .setDuration(170)
            .setInterpolator(Motion.EASE)
            .withEndAction(this::safeSuperDismiss)
            .start();
      } else safeSuperDismiss();
    }
  }

  int dp(float value) {
    return Math.round(value * c.getResources().getDisplayMetrics().density);
  }

  LinearLayout column() {
    LinearLayout v =
        new LinearLayout(c) {
          @Override
          protected void onAttachedToWindow() {
            super.onAttachedToWindow();
            Motion.install(this);
          }
        };
    v.setOrientation(LinearLayout.VERTICAL);
    return v;
  }

  LinearLayout row() {
    return row(10);
  }

  LinearLayout row(int spacing) {
    LinearLayout v =
        new LinearLayout(c) {
          @Override
          public void addView(View child, int index, android.view.ViewGroup.LayoutParams params) {
            if (getChildCount() > 0
                && params instanceof android.view.ViewGroup.MarginLayoutParams) {
              android.view.ViewGroup.MarginLayoutParams margins =
                  (android.view.ViewGroup.MarginLayoutParams) params;
              margins.setMarginStart(Math.max(margins.getMarginStart(), dp(spacing)));
            }
            super.addView(child, index, params);
          }
        };
    v.setGravity(Gravity.CENTER_VERTICAL);
    return v;
  }

  LinearLayout actions() {
    if (c.getResources().getConfiguration().screenWidthDp >= 370
        && c.getResources().getConfiguration().fontScale <= 1.2f) return row();
    LinearLayout layout =
        new LinearLayout(c) {
          @Override
          public void addView(View child, int index, android.view.ViewGroup.LayoutParams params) {
            LinearLayout.LayoutParams stacked = new LinearLayout.LayoutParams(-1, -2);
            if (getChildCount() > 0) stacked.topMargin = dp(10);
            super.addView(child, index, stacked);
          }
        };
    layout.setOrientation(LinearLayout.VERTICAL);
    return layout;
  }

  GradientDrawable shape(int color, float radius) {
    GradientDrawable d = new GradientDrawable();
    d.setColor(color);
    d.setCornerRadius(dp(radius));
    return d;
  }

  GradientDrawable shape(int color, float radius, int strokeColor) {
    GradientDrawable d = shape(color, radius);
    d.setStroke(Math.max(1, dp(1)), strokeColor);
    return d;
  }

  GradientDrawable topRoundedShape(int color, float radius, int strokeColor) {
    GradientDrawable d = new GradientDrawable();
    d.setColor(color);
    float r = dp(radius);
    d.setCornerRadii(new float[] {r, r, r, r, 0, 0, 0, 0});
    if (strokeColor != 0) d.setStroke(Math.max(1, dp(1)), strokeColor);
    return d;
  }

  static int bottomInset(WindowInsets insets) {
    if (android.os.Build.VERSION.SDK_INT >= 30) {
      android.graphics.Insets sys = insets.getInsets(WindowInsets.Type.systemBars() | WindowInsets.Type.ime());
      return sys.bottom;
    }
    return insets.getSystemWindowInsetBottom();
  }

  void configureDialogWindow(Window w, boolean bottomSheet, int bgColor, boolean lightBars) {
    if (w == null) return;
    w.setBackgroundDrawable(bottomSheet ? new android.graphics.drawable.ColorDrawable(Color.TRANSPARENT) : new android.graphics.drawable.ColorDrawable(bgColor));
    w.addFlags(WindowManager.LayoutParams.FLAG_DRAWS_SYSTEM_BAR_BACKGROUNDS);
    w.clearFlags(WindowManager.LayoutParams.FLAG_TRANSLUCENT_STATUS | WindowManager.LayoutParams.FLAG_TRANSLUCENT_NAVIGATION);
    w.setNavigationBarColor(Color.TRANSPARENT);
    w.setStatusBarColor(Color.TRANSPARENT);
    if (android.os.Build.VERSION.SDK_INT >= 28) {
      WindowManager.LayoutParams lp = w.getAttributes();
      lp.layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES;
      w.setAttributes(lp);
    }
    if (android.os.Build.VERSION.SDK_INT >= 30) {
      w.setDecorFitsSystemWindows(false);
      WindowInsetsController controller = w.getInsetsController();
      if (controller != null) {
        int mask = WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS | WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS;
        controller.setSystemBarsAppearance(lightBars ? mask : 0, mask);
      }
    } else {
      int flags = View.SYSTEM_UI_FLAG_LAYOUT_STABLE | View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION;
      if (!bottomSheet) flags |= View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN;
      if (lightBars) {
        flags |= View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR;
        if (android.os.Build.VERSION.SDK_INT >= 26) flags |= View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR;
      }
      w.getDecorView().setSystemUiVisibility(flags);
    }
  }

  TextView text(String value, int size, int color) {
    TextView v = new TextView(c);
    v.setText(value);
    v.setTextSize(size);
    v.setTextColor(color);
    Compat.font(v, R.font.dm_sans, 400);
    v.setIncludeFontPadding(false);
    v.setLineSpacing(0, 1);
    v.setFontFeatureSettings("kern");
    return v;
  }

  TextView title(String value, int size) {
    TextView v = text(value, size, INK);
    Compat.font(v, size >= 25 ? R.font.manrope : R.font.dm_sans, size >= 25 ? 700 : 600);
    return v;
  }

  TextView handwritten(String value, int size) {
    TextView view = text(value, size, INK);
    Compat.font(view, R.font.caveat, 500);
    return view;
  }

  TextView quote(String text, int size) {
    TextView v = new Motion.LivingQuote(c);
    v.setText(text);
    v.setTextSize(size);
    v.setTextColor(INK);
    Compat.font(v, R.font.manrope, 400);
    v.setLineSpacing(dp(5), 1);
    v.setPadding(dp(3), dp(5), dp(3), dp(5));
    return v;
  }

  TextView label(String value) {
    TextView v = text(value.toUpperCase(java.util.Locale.ROOT), 10, PURPLE);
    v.setLetterSpacing(.13f);
    Compat.font(v, R.font.manrope, 700);
    return v;
  }

  void add(LinearLayout parent, View view, int top) {
    LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(-1, -2);
    p.topMargin = dp(top);
    parent.addView(view, p);
  }

  void gap(LinearLayout parent, int height) {
    View v = new View(c);
    parent.addView(v, new LinearLayout.LayoutParams(1, dp(height)));
  }

  LinearLayout card(LinearLayout parent, int color) {
    LinearLayout v = column();
    v.setPadding(dp(20), dp(20), dp(20), dp(20));
    v.setBackground(color == Color.WHITE ? shape(color, 24, 0x176b5cb5) : shape(color, 24));
    add(parent, v, 16);
    return v;
  }

  Button button(String title, boolean primary, Runnable action) {
    Button v =
        new Button(c) {
          @Override
          public void setEnabled(boolean enabled) {
            super.setEnabled(enabled);
            setAlpha(enabled ? 1f : .45f);
          }
        };
    v.setText(title);
    v.setAllCaps(false);
    v.setTextSize(15);
    Compat.font(v, R.font.dm_sans, 650);
    v.setTextColor(primary ? Color.WHITE : PURPLE);
    v.setMinHeight(dp(48));
    v.setMinimumHeight(dp(48));
    v.setPadding(dp(14), dp(12), dp(14), dp(12));
    v.setBackground(
        new RippleDrawable(
            ColorStateList.valueOf(0x226b5cb5), shape(primary ? PRIMARY : PALE, 16), null));
    v.setStateListAnimator(null);
    v.setIncludeFontPadding(false);
    v.setMinWidth(0);
    v.setMinimumWidth(0);
    if (action != null) v.setOnClickListener(w -> action.run());
    return v;
  }

  Button textButton(String title, Runnable action) {
    Button button = button(title, false, action);
    button.setBackground(new RippleDrawable(ColorStateList.valueOf(0x186b5cb5), shape(PALE, 18, 0x166b5cb5), shape(Color.WHITE, 18)));
    button.setMinHeight(dp(38));
    button.setMinimumHeight(dp(38));
    button.setTextSize(14);
    button.setPadding(dp(14), dp(6), dp(14), dp(6));
    return button;
  }

  Button pillButton(String title, boolean primary, Runnable action) {
    Button button = button(title, primary, action);
    button.setBackground(
        new RippleDrawable(
            ColorStateList.valueOf(0x226b5cb5),
            shape(primary ? PRIMARY : PALE, 999, primary ? PRIMARY : 0x1a6b5cb5),
            null));
    button.setMinHeight(dp(38));
    button.setMinimumHeight(dp(38));
    button.setTextSize(14);
    button.setPadding(dp(16), dp(7), dp(16), dp(7));
    return button;
  }

  Dialog fullScreenDialog() {
    return fullScreenDialog(BG, true);
  }

  Dialog fullScreenDialog(int bgColor, boolean lightBars) {
    Dialog d =
        new Dialog(c, android.R.style.Theme_Material_Light_NoActionBar) {
          @Override
          public boolean dispatchTouchEvent(MotionEvent ev) {
            dismissKeyboardOnOutsideTap(c, getWindow(), ev, getWindow() == null ? null : getWindow().getDecorView());
            return super.dispatchTouchEvent(ev);
          }

          @Override
          public void show() {
            super.show();
            Window w = getWindow();
            if (w != null) {
              w.setLayout(-1, -1);
              configureDialogWindow(w, false, bgColor, lightBars);
            }
          }
        };
    d.requestWindowFeature(Window.FEATURE_NO_TITLE);
    return d;
  }

  void applyWindowInsets(View root, int leftDp, int topDp, int rightDp, int bottomDp) {
    root.setPadding(dp(leftDp), dp(topDp), dp(rightDp), dp(bottomDp));
    root.setOnApplyWindowInsetsListener(
        (v, insets) -> {
          if (android.os.Build.VERSION.SDK_INT >= 30) {
            android.graphics.Insets sys = insets.getInsets(WindowInsets.Type.systemBars() | WindowInsets.Type.ime());
            v.setPadding(dp(leftDp) + sys.left, dp(topDp) + sys.top, dp(rightDp) + sys.right, dp(bottomDp) + sys.bottom);
          } else {
            v.setPadding(
                dp(leftDp) + insets.getSystemWindowInsetLeft(),
                dp(topDp) + insets.getSystemWindowInsetTop(),
                dp(rightDp) + insets.getSystemWindowInsetRight(),
                dp(bottomDp) + insets.getSystemWindowInsetBottom());
          }
          return insets;
        });
  }

  EditText input(String hint, String value, int max, boolean multiline) {
    EditText v = new EditText(c);
    v.setTextSize(16);
    Compat.font(v, R.font.dm_sans, 400);
    v.setTextColor(INK);
    v.setHintTextColor(MUTED);
    v.setHint(hint);
    v.setText(value);
    v.setPadding(dp(14), dp(13), dp(14), dp(13));
    v.setBackground(shape(BG, 12));
    v.setMinHeight(dp(52));
    v.setFilters(new InputFilter[] {new InputFilter.LengthFilter(max)});
    v.setSingleLine(!multiline);
    v.setInputType(
        android.text.InputType.TYPE_CLASS_TEXT
            | android.text.InputType.TYPE_TEXT_FLAG_AUTO_CORRECT
            | (multiline
                ? android.text.InputType.TYPE_TEXT_FLAG_MULTI_LINE
                    | android.text.InputType.TYPE_TEXT_FLAG_CAP_SENTENCES
                : android.text.InputType.TYPE_TEXT_FLAG_CAP_SENTENCES));
    if (multiline) {
      v.setMinLines(3);
      v.setGravity(Gravity.TOP | Gravity.START);
    }
    return v;
  }

  Spinner spinner(String[] choices, int selected) {
    return spinner(choices, selected, Color.TRANSPARENT, 0);
  }

  Spinner spinner(String[] choices, int selected, int fillColor, int strokeColor) {
    Spinner v = new Spinner(c);
    boolean framed = fillColor != Color.TRANSPARENT;
    ArrayAdapter<String> adapter =
        new ArrayAdapter<String>(c, android.R.layout.simple_spinner_item, choices) {
          private TextView styled(int position, View convert, boolean dropdown) {
            TextView t = convert instanceof TextView ? (TextView) convert : new TextView(c);
            t.setText(getItem(position));
            boolean active = dropdown && position == v.getSelectedItemPosition();
            Compat.font(t, R.font.dm_sans, dropdown ? (active ? 650 : 400) : 500);
            t.setTextColor(active ? PURPLE : INK);
            t.setTextSize(15);
            t.setIncludeFontPadding(false);
            t.setSingleLine(true);
            t.setEllipsize(android.text.TextUtils.TruncateAt.END);
            t.setGravity(Gravity.CENTER_VERTICAL | Gravity.START);
            t.setTextAlignment(View.TEXT_ALIGNMENT_VIEW_START);
            if (dropdown) {
              t.setPadding(dp(16), dp(12), dp(16), dp(12));
              t.setMinimumHeight(dp(46));
            } else {
              t.setPadding(framed ? dp(14) : dp(4), 0, dp(28), 0);
              t.setMinimumHeight(dp(44));
            }
            return t;
          }

          @Override
          public View getView(int position, View convert, ViewGroup parent) {
            return styled(position, convert, false);
          }

          @Override
          public View getDropDownView(int position, View convert, ViewGroup parent) {
            return styled(position, convert, true);
          }
        };
    v.setAdapter(adapter);
    v.setGravity(Gravity.CENTER_VERTICAL | Gravity.START);
    v.setSelection(Math.max(0, Math.min(choices.length - 1, selected)));
    v.setMinimumHeight(dp(44));
    Glyph chevron = new Glyph("chevron.down", PURPLE);
    android.graphics.drawable.Drawable base =
        framed
            ? (strokeColor != 0 ? shape(fillColor, 12, strokeColor) : shape(fillColor, 12))
            : new android.graphics.drawable.ColorDrawable(Color.TRANSPARENT);
    android.graphics.drawable.LayerDrawable bg =
        new android.graphics.drawable.LayerDrawable(
            new android.graphics.drawable.Drawable[] {base, chevron}) {
          @Override
          public boolean getPadding(Rect padding) {
            padding.set(0, 0, 0, 0);
            return false;
          }
        };
    bg.setLayerSize(1, dp(16), dp(16));
    bg.setLayerGravity(1, Gravity.END | Gravity.CENTER_VERTICAL);
    bg.setLayerInsetRight(1, framed ? dp(10) : dp(4));
    v.setBackground(bg);
    v.setPadding(0, 0, 0, 0);
    v.setPopupBackgroundDrawable(shape(Color.WHITE, 16, 0x246b5cb5));
    return v;
  }

  ImageView image(LinearLayout parent, String description, int height) {
    ImageView view = new Motion.LivingImage(c);
    view.setContentDescription(description);
    view.setScaleType(ImageView.ScaleType.CENTER_CROP);
    view.setBackground(shape(PALE, 16));
    view.setClipToOutline(true);
    LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(-1, dp(height));
    p.topMargin = dp(12);
    parent.addView(view, p);
    return view;
  }

  ScrollView scroll(LinearLayout content) {
    ScrollView s = new ScrollView(c);
    s.setFillViewport(true);
    s.setClipToPadding(false);
    s.addView(content);
    return s;
  }

  static final class Icon extends View {
    private final Paint p = new Paint(3);
    private final int kind, color;

    Icon(Context context, int kind, int color) {
      super(context);
      this.kind = kind;
      this.color = color;
      setImportantForAccessibility(IMPORTANT_FOR_ACCESSIBILITY_NO);
    }

    protected void onDraw(Canvas canvas) {
      super.onDraw(canvas);
      canvas.save();
      canvas.scale(getWidth() / 24f, getHeight() / 24f);
      p.setColor(color);
      p.setStyle(Paint.Style.STROKE);
      p.setStrokeWidth(1.7f);
      p.setStrokeCap(Paint.Cap.ROUND);
      p.setStrokeJoin(Paint.Join.ROUND);
      Path q = new Path();
      if (kind == 0) {
        q.moveTo(3, 10);
        q.lineTo(12, 3);
        q.lineTo(21, 10);
        q.moveTo(5, 9);
        q.lineTo(5, 21);
        q.lineTo(10, 21);
        q.lineTo(10, 14);
        q.lineTo(14, 14);
        q.lineTo(14, 21);
        q.lineTo(19, 21);
        q.lineTo(19, 9);
        canvas.drawPath(q, p);
      }
      if (kind == 1) {
        canvas.drawRoundRect(3, 4, 21, 21, 3, 3, p);
        canvas.drawCircle(8, 9, 1.5f, p);
        q.moveTo(3, 17);
        q.lineTo(10, 12);
        q.lineTo(15, 17);
        q.lineTo(18, 14);
        q.lineTo(21, 17);
        canvas.drawPath(q, p);
      }
      if (kind == 2) {
        q.moveTo(10, 18);
        q.lineTo(10, 5);
        q.lineTo(20, 3);
        q.lineTo(20, 16);
        canvas.drawPath(q, p);
        canvas.drawOval(4, 16, 10, 21, p);
        canvas.drawOval(14, 14, 20, 19, p);
        q.moveTo(10, 9);
        q.lineTo(20, 7);
        canvas.drawPath(q, p);
      }
      if (kind == 3) {
        q.moveTo(12, 21);
        q.cubicTo(-7, 8, 6, -1, 12, 7);
        q.cubicTo(18, -1, 31, 8, 12, 21);
        canvas.drawPath(q, p);
      }
      if (kind == 5) {
        canvas.drawCircle(8, 9, 3, p);
        canvas.drawCircle(17, 9, 3, p);
        q.moveTo(11, 10);
        q.quadTo(11, 17, 5, 18);
        q.moveTo(20, 10);
        q.quadTo(20, 17, 14, 18);
        canvas.drawPath(q, p);
      }
      if (kind == 4) {
        canvas.drawRoundRect(2, 3, 22, 19, 4, 4, p);
        q.moveTo(7, 19);
        q.lineTo(7, 23);
        q.lineTo(12, 19);
        canvas.drawPath(q, p);
        p.setTextSize(11);
        p.setStyle(Paint.Style.FILL);
        p.setTypeface(Typeface.DEFAULT_BOLD);
        canvas.drawText("Aя", 5, 15, p);
      }
      if (kind == 6) {
        q.moveTo(12, 1);
        q.cubicTo(13, 8, 16, 11, 23, 12);
        q.cubicTo(16, 13, 13, 16, 12, 23);
        q.cubicTo(11, 16, 8, 13, 1, 12);
        q.cubicTo(8, 11, 11, 8, 12, 1);
        p.setStyle(Paint.Style.FILL);
        canvas.drawPath(q, p);
      }
      canvas.restore();
    }
  }

  static final class ZoomImage extends ImageView {
    interface SwipeListener { void onSwipe(int delta); }
    private float zoom = 1, dx, dy, lastX, lastY, downX, downY;
    private final ScaleGestureDetector scale;
    private SwipeListener onSwipe;

    void setOnSwipe(SwipeListener listener) {
      this.onSwipe = listener;
    }

    ZoomImage(Context context) {
      super(context);
      setScaleType(ScaleType.FIT_CENTER);
      scale =
          new ScaleGestureDetector(
              context,
              new ScaleGestureDetector.SimpleOnScaleGestureListener() {
                public boolean onScale(ScaleGestureDetector detector) {
                  zoom = Math.max(1, Math.min(5, zoom * detector.getScaleFactor()));
                  invalidate();
                  return true;
                }
              });
    }

    void reset() {
      zoom = 1;
      dx = dy = 0;
      invalidate();
    }

    protected void onDraw(Canvas c) {
      c.save();
      c.translate(dx, dy);
      c.scale(zoom, zoom, getWidth() / 2f, getHeight() / 2f);
      super.onDraw(c);
      c.restore();
    }

    public boolean onTouchEvent(android.view.MotionEvent e) {
      scale.onTouchEvent(e);
      if (e.getActionMasked() == MotionEvent.ACTION_DOWN) {
        downX = lastX = e.getX();
        downY = lastY = e.getY();
      } else if (e.getActionMasked() == MotionEvent.ACTION_MOVE
          && !scale.isInProgress()
          && zoom > 1) {
        dx += e.getX() - lastX;
        dy += e.getY() - lastY;
        float maxX = getWidth() * (zoom - 1) / 2, maxY = getHeight() * (zoom - 1) / 2;
        dx = Math.max(-maxX, Math.min(maxX, dx));
        dy = Math.max(-maxY, Math.min(maxY, dy));
        invalidate();
      }
      if (e.getActionMasked() == MotionEvent.ACTION_UP && zoom == 1 && !scale.isInProgress()) {
        float totalDx = e.getX() - downX;
        float totalDy = e.getY() - downY;
        float threshold = 52f * getResources().getDisplayMetrics().density;
        if (onSwipe != null && Math.abs(totalDx) > Math.abs(totalDy) * 1.3f && Math.abs(totalDx) > threshold) {
          onSwipe.onSwipe(totalDx < 0 ? 1 : -1);
        } else if (hasOnClickListeners()) {
          performClick();
        }
      }
      lastX = e.getX();
      lastY = e.getY();
      if (zoom == 1) {
        dx = dy = 0;
      }
      return true;
    }
  }
}
