#!/usr/bin/env bash
# Membungkus game (index.html) menjadi PertempuranOrbit.apk. Dijalankan oleh .github/workflows/apk.yml
set -euo pipefail
ROOT="$PWD"
P="$ROOT/build-android"
A="$P/app/src/main"
rm -rf "$P"
mkdir -p "$A/java/id/jsjetak/orbit" "$A/res/drawable-nodpi" "$A/assets"

# File game
cp index.html manifest.json icon-192.png icon-512.png latar-lobi.jpg bumi-*.jpg "$A/assets/"
cp icon-512.png "$A/res/drawable-nodpi/icon.png"

# Intro studio: file .mp4 di repo otomatis diputar saat game dibuka
v="$(ls *.mp4 2>/dev/null | head -n1 || true)"
if [ -n "$v" ]; then mkdir -p "$A/res/raw"; cp "$v" "$A/res/raw/intro.mp4"; fi

# Simpan pustaka di dalam APK supaya tidak perlu diunduh saat game dibuka
for url in \
  https://cdnjs.cloudflare.com/ajax/libs/three.js/r128/three.min.js \
  https://www.gstatic.com/firebasejs/10.12.2/firebase-app-compat.js \
  https://www.gstatic.com/firebasejs/10.12.2/firebase-database-compat.js
do
  f="${url##*/}"
  curl -fsSL --retry 3 "$url" -o "$A/assets/$f"
done

# Tambahan khusus APK di akhir halaman (saat ini kosong: resolusi mengikuti game asli)
cat > "$A/assets/tambahan.html" <<'H'
<!-- apk -->
H

# Layar loading: baru hilang setelah gambar stabil (paling cepat 3 detik, paling lama 15 detik)
cat > "$A/assets/loading.html" <<'H'
<style>#muat{visibility:visible!important}</style>
<div id="muat" style="position:fixed;inset:0;z-index:2147483647;background:#020618;color:#fff;display:flex;flex-direction:column;align-items:center;justify-content:center;font:600 20px sans-serif;letter-spacing:.3em;transition:opacity .4s">
DUA BUMI<div style="margin-top:22px;width:220px;height:5px;background:#ffffff22"><div id="muatbar" style="width:0;height:100%;background:#e8762c"></div></div>
<div style="margin-top:14px;font-size:12px;opacity:.6">MEMUAT...</div></div>
<script>
(() => {
  const el = document.getElementById('muat'), bar = document.getElementById('muatbar');
  let mulai = 0, lalu = 0, lancar = 0;
  requestAnimationFrame(function cek(kini) {
    if (!mulai) mulai = lalu = kini; // waktu dihitung sejak layar loading benar-benar tampil
    const lama = kini - mulai;
    lancar = kini - lalu < 40 ? lancar + 1 : 0; lalu = kini;
    bar.style.width = Math.min(95, lama / 60) + '%';
    if ((document.readyState === 'complete' && lama > 3000 && lancar > 45) || lama > 15000) {
      bar.style.width = '100%'; el.style.opacity = 0; setTimeout(() => el.remove(), 400);
    } else requestAnimationFrame(cek);
  });
})();
</script>
H
cat > "$P/settings.gradle" <<'G'
pluginManagement { repositories { google(); mavenCentral(); gradlePluginPortal() } }
dependencyResolutionManagement { repositories { google(); mavenCentral() } }
rootProject.name = 'PertempuranOrbit'
include ':app'
G

cat > "$P/app/build.gradle" <<'G'
plugins { id 'com.android.application' version '8.5.2' }
android {
    namespace 'id.jsjetak.orbit'
    compileSdk 34
    defaultConfig {
        applicationId 'id.jsjetak.orbit'
        minSdk 24
        targetSdk 34
        def n = (System.getenv('GITHUB_RUN_NUMBER') ?: '1') as int
        versionCode n
        versionName "1.$n"
    }
    signingConfigs {
        tetap {
            storeFile file('../kunci.p12')
            storeType 'PKCS12'
            storePassword System.getenv('KEYSTORE_PASS') ?: ''
            keyAlias 'orbit'
            keyPassword System.getenv('KEYSTORE_PASS') ?: ''
        }
    }
    buildTypes { release { signingConfig System.getenv('KEYSTORE_B64') ? signingConfigs.tetap : signingConfigs.debug } }
    lint { checkReleaseBuilds false }
}
G

cat > "$A/AndroidManifest.xml" <<'X'
<?xml version="1.0" encoding="utf-8"?>
<manifest xmlns:android="http://schemas.android.com/apk/res/android">
    <uses-permission android:name="android.permission.INTERNET" />
    <uses-permission android:name="android.permission.VIBRATE" />
    <application android:label="Pertempuran Orbit" android:icon="@drawable/icon"
        android:theme="@android:style/Theme.Black.NoTitleBar.Fullscreen">
        <activity android:name=".MainActivity" android:exported="true"
            android:screenOrientation="sensorLandscape"
            android:configChanges="orientation|screenSize|screenLayout|smallestScreenSize|keyboard|keyboardHidden|uiMode">
            <intent-filter>
                <action android:name="android.intent.action.MAIN" />
                <category android:name="android.intent.category.LAUNCHER" />
            </intent-filter>
        </activity>
    </application>
</manifest>
X

cat > "$A/java/id/jsjetak/orbit/MainActivity.java" <<'J'
package id.jsjetak.orbit;

import android.app.Activity;
import android.content.Intent;
import android.content.SharedPreferences;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.view.DisplayCutout;
import android.view.View;
import android.view.WindowManager;
import android.webkit.*;
import android.widget.FrameLayout;
import android.widget.Toast;
import android.widget.VideoView;
import java.io.*;
import java.net.HttpURLConnection;
import java.net.URL;

public class MainActivity extends Activity {
    private static final String HOST = "appassets.androidplatform.net";
    // Game terbaru diambil dari GitHub Pages milik repo ini
    private static final String SUMBER = "https://jsjetaksindangwangi.github.io/pertempuran-orbit/";
    private WebView web;
    private ValueCallback<Uri[]> pilihFile;
    private long tekanKembali;
    private View layarIntro;
    private VideoView intro;
    private int posisiIntro;

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        layarPenuh();
        web = new WebView(this);
        WebSettings s = web.getSettings();
        s.setJavaScriptEnabled(true);
        s.setDomStorageEnabled(true);
        s.setMediaPlaybackRequiresUserGesture(false);

        web.setWebViewClient(new WebViewClient() {
            @Override
            public WebResourceResponse shouldInterceptRequest(WebView v, WebResourceRequest r) {
                Uri u = r.getUrl();
                if (!HOST.equals(u.getHost())) return null;
                String p = u.getPath().substring(1);
                if (p.isEmpty()) p = "index.html";
                String mime = p.endsWith(".html") ? "text/html"
                        : p.endsWith(".js") ? "application/javascript"
                        : p.endsWith(".json") ? "application/json"
                        : p.endsWith(".png") ? "image/png" : p.endsWith(".jpg") ? "image/jpeg" : "application/octet-stream";
                try {
                    if (p.equals("index.html")) return new WebResourceResponse(mime, "UTF-8", halamanGame());
                    return new WebResourceResponse(mime, "UTF-8", getAssets().open(p));
                } catch (IOException e) {
                    // file baru yang belum ada di dalam APK diambil langsung dari GitHub Pages
                    try {
                        return new WebResourceResponse(mime, "UTF-8", sambung(SUMBER + u.getEncodedPath().substring(1)).getInputStream());
                    } catch (IOException x) {
                        return new WebResourceResponse("text/plain", "UTF-8", 404, "Not Found", null, null);
                    }
                }
            }

            @Override
            public void onPageFinished(WebView v, String url) {
                for (int jeda : new int[] {300, 1200, 3000}) v.postDelayed(segarkan, jeda);
            }

            @Override
            public boolean shouldOverrideUrlLoading(WebView v, WebResourceRequest r) {
                if (HOST.equals(r.getUrl().getHost())) return false;
                try { startActivity(new Intent(Intent.ACTION_VIEW, r.getUrl())); } catch (Exception e) { }
                return true;
            }
        });

        web.setWebChromeClient(new WebChromeClient() {
            @Override
            public boolean onShowFileChooser(WebView v, ValueCallback<Uri[]> cb, FileChooserParams params) {
                if (pilihFile != null) pilihFile.onReceiveValue(null);
                pilihFile = cb;
                try {
                    startActivityForResult(params.createIntent(), 1);
                } catch (Exception e) {
                    pilihFile = null;
                    return false;
                }
                return true;
            }
        });

        // Pakai seluruh layar, lalu beri jarak hanya di sisi yang ada kamera/poni
        FrameLayout bingkai = new FrameLayout(this);
        bingkai.setBackgroundColor(0xFF000000);
        bingkai.addView(web);
        if (Build.VERSION.SDK_INT >= 28) {
            WindowManager.LayoutParams lp = getWindow().getAttributes();
            lp.layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES;
            getWindow().setAttributes(lp);
            bingkai.setOnApplyWindowInsetsListener((v, insets) -> {
                DisplayCutout c = insets.getDisplayCutout();
                if (c == null) v.setPadding(0, 0, 0, 0);
                else v.setPadding(c.getSafeInsetLeft(), c.getSafeInsetTop(), c.getSafeInsetRight(), c.getSafeInsetBottom());
                return insets;
            });
        }
        bingkai.addOnLayoutChangeListener((v, l, t, r, b, ol, ot, or, ob) -> {
            if (r - l != or - ol || b - t != ob - ot) web.postDelayed(segarkan, 200);
        });
        setContentView(bingkai);
        putarIntro(bingkai);
        web.loadUrl("https://" + HOST + "/index.html");
    }

    // Intro diputar di atas game; game tetap memuat di belakangnya. Ketuk layar untuk melewati.
    private void putarIntro(FrameLayout bingkai) {
        int id = getResources().getIdentifier("intro", "raw", getPackageName());
        if (id == 0) return;
        FrameLayout layar = new FrameLayout(this);
        layar.setBackgroundColor(0xFF000000);
        intro = new VideoView(this);
        layar.addView(intro, new FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT, android.view.Gravity.CENTER));
        intro.setOnCompletionListener(m -> tutupIntro());
        intro.setOnErrorListener((m, a, b) -> { tutupIntro(); return true; });
        layar.setOnTouchListener((v, e) -> { tutupIntro(); return true; });
        layarIntro = layar;
        bingkai.addView(layar);
        intro.setVideoURI(Uri.parse("android.resource://" + getPackageName() + "/" + id));
        intro.start();
        layar.postDelayed(this::tutupIntro, 15000);
    }

    private void tutupIntro() {
        if (layarIntro == null) return;
        View v = layarIntro;
        layarIntro = null;
        intro.stopPlayback();
        intro = null;
        ((FrameLayout) v.getParent()).removeView(v);
        web.post(segarkan);
    }

    @Override
    protected void onActivityResult(int code, int result, Intent data) {
        if (code == 1 && pilihFile != null) {
            pilihFile.onReceiveValue(WebChromeClient.FileChooserParams.parseResult(result, data));
            pilihFile = null;
        }
    }

    private static HttpURLConnection sambung(String alamat) throws IOException {
        HttpURLConnection c = (HttpURLConnection) new URL(alamat).openConnection();
        c.setConnectTimeout(5000);
        c.setReadTimeout(6000);
        return c;
    }

    private static byte[] baca(InputStream in, long batas) throws IOException {
        try (InputStream i = in; ByteArrayOutputStream o = new ByteArrayOutputStream()) {
            byte[] b = new byte[65536];
            for (int n; (n = i.read(b)) > 0; ) {
                if (System.currentTimeMillis() > batas) throw new IOException("terlalu lama");
                o.write(b, 0, n);
            }
            return o.toByteArray();
        }
    }

    // Versi terbaru dari internet; kalau gagal pakai simpanan terakhir; kalau belum ada pakai bawaan APK
    private InputStream halamanGame() throws IOException {
        File simpanan = new File(getFilesDir(), "index.html");
        SharedPreferences catatan = getSharedPreferences("update", MODE_PRIVATE);
        try {
            HttpURLConnection c = sambung(SUMBER + "index.html");
            c.setUseCaches(false);
            String tanda = catatan.getString("etag", null);
            if (tanda != null && simpanan.exists()) c.setRequestProperty("If-None-Match", tanda);
            if (c.getResponseCode() == 200) {
                byte[] isi = baca(c.getInputStream(), System.currentTimeMillis() + 15000);
                if (new String(isi, "UTF-8").trim().endsWith("</html>")) {
                    File sementara = new File(getFilesDir(), "index.baru");
                    try (OutputStream o = new FileOutputStream(sementara)) { o.write(isi); }
                    if (sementara.renameTo(simpanan)) catatan.edit().putString("etag", c.getHeaderField("ETag")).apply();
                }
            }
        } catch (IOException e) {
            // tidak ada internet: lanjut dengan simpanan
        }
        InputStream sumber = simpanan.exists() ? new FileInputStream(simpanan) : getAssets().open("index.html");
        String html = rakit(new String(baca(sumber, Long.MAX_VALUE), "UTF-8"),
                new String(baca(getAssets().open("loading.html"), Long.MAX_VALUE), "UTF-8"),
                new String(baca(getAssets().open("tambahan.html"), Long.MAX_VALUE), "UTF-8"));
        return new ByteArrayInputStream(html.getBytes("UTF-8"));
    }

    // Pasang pustaka lokal, layar loading, dan perbaikan lobby ke halaman game
    static String rakit(String html, String loading, String tambahan) {
        for (String alamat : new String[] {
                "https://cdnjs.cloudflare.com/ajax/libs/three.js/r128/three.min.js",
                "https://www.gstatic.com/firebasejs/10.12.2/firebase-app-compat.js",
                "https://www.gstatic.com/firebasejs/10.12.2/firebase-database-compat.js"})
            html = html.replace(alamat, alamat.substring(alamat.lastIndexOf('/') + 1));
        int body = html.indexOf("<body");
        int akhir = body < 0 ? -1 : html.indexOf('>', body);
        if (akhir >= 0) html = html.substring(0, akhir + 1) + loading + html.substring(akhir + 1);
        return html + tambahan;
    }

    private void layarPenuh() {
        getWindow().getDecorView().setSystemUiVisibility(
                View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY | View.SYSTEM_UI_FLAG_FULLSCREEN
                | View.SYSTEM_UI_FLAG_HIDE_NAVIGATION);
    }

    // Sembunyikan lagi bar sistem dan minta game menghitung ulang ukuran layar
    private final Runnable segarkan = () -> {
        layarPenuh();
        web.requestLayout();
        web.evaluateJavascript("dispatchEvent(new Event('resize'))", null);
    };

    @Override
    public void onWindowFocusChanged(boolean focus) {
        super.onWindowFocusChanged(focus);
        if (focus) web.post(segarkan);
    }

    @Override
    public void onBackPressed() {
        if (System.currentTimeMillis() - tekanKembali < 2000) {
            super.onBackPressed();
        } else {
            tekanKembali = System.currentTimeMillis();
            Toast.makeText(this, "Tekan sekali lagi untuk keluar", Toast.LENGTH_SHORT).show();
        }
    }

    @Override
    protected void onPause() { if (intro != null) { posisiIntro = intro.getCurrentPosition(); intro.pause(); } web.onPause(); super.onPause(); }

    @Override
    protected void onResume() { super.onResume(); web.onResume(); if (intro != null && posisiIntro > 0) { intro.seekTo(posisiIntro); intro.start(); } }
}
J

# Kunci tetap diambil dari Secrets GitHub, tidak pernah disimpan di repo
if [ -n "${KEYSTORE_B64:-}" ]; then
  printf '%s' "$KEYSTORE_B64" | tr -d '[:space:]' | base64 -d > "$P/kunci.p12"
else
  echo "::warning::Secret KEYSTORE_B64 belum ada, APK memakai kunci sementara"
fi

gradle -p "$P" --no-daemon assembleRelease
cp "$P/app/build/outputs/apk/release/app-release.apk" "$ROOT/PertempuranOrbit.apk"
