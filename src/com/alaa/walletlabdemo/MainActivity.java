package com.alaa.walletlabdemo;

import android.app.Activity;
import android.graphics.Color;
import android.os.Bundle;
import android.webkit.WebResourceRequest;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import java.io.InputStream;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;

/** Local training app. No internet permission, no external navigation, no native bridge. */
public final class MainActivity extends Activity {
    private WebView web;
    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        getWindow().setStatusBarColor(Color.rgb(41,34,51));
        getWindow().setNavigationBarColor(Color.rgb(41,34,51));
        web = new WebView(this);
        web.setBackgroundColor(Color.WHITE);
        web.getSettings().setJavaScriptEnabled(true);
        web.getSettings().setDomStorageEnabled(false);
        web.getSettings().setBlockNetworkLoads(true);
        web.getSettings().setAllowFileAccess(false);
        web.getSettings().setAllowContentAccess(false);
        web.getSettings().setJavaScriptCanOpenWindowsAutomatically(false);
        web.getSettings().setSupportMultipleWindows(false);
        web.getSettings().setTextZoom(100);
        web.setWebViewClient(new WebViewClient() {
            @Override public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) { return true; }
            @Override public boolean shouldOverrideUrlLoading(WebView view, String url) { return true; }
        });
        setContentView(web);
        try (InputStream input = getAssets().open("index.html"); ByteArrayOutputStream bytes = new ByteArrayOutputStream()) {
            byte[] chunk = new byte[8192];
            int count;
            while ((count = input.read(chunk)) != -1) bytes.write(chunk,0,count);
            web.loadDataWithBaseURL("https://wallet-lab.invalid/",new String(bytes.toByteArray(),StandardCharsets.UTF_8),"text/html","UTF-8",null);
        } catch (IOException error) {
            web.loadDataWithBaseURL(null,"<html lang='ar' dir='rtl'><body><h2>محفظتي — محاكاة تدريبية</h2><p>تعذر فتح النموذج المحلي.</p></body></html>","text/html","UTF-8",null);
        }
    }
    @Override protected void onDestroy() {
        if(web != null) {web.stopLoading();web.destroy();web=null;}
        super.onDestroy();
    }
}
