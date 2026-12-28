package com.alaa.walletlabdemo;

import android.app.Activity;
import android.content.Intent;
import android.content.ActivityNotFoundException;
import android.net.Uri;
import android.widget.Toast;
import android.graphics.Color;
import android.os.Bundle;
import android.webkit.WebResourceRequest;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import java.io.InputStream;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;

/** Local training notes and official dialer handoff. No Internet, SMS, or call permission. */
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
            @Override public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) {
                if(request.isForMainFrame()) handleLocalAction(request.getUrl());
                return true;
            }
            @Override public boolean shouldOverrideUrlLoading(WebView view, String url) {
                handleLocalAction(Uri.parse(url));
                return true;
            }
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
    private void handleLocalAction(Uri uri) {
        // The only external action is a user-initiated shortcut to the official dialer.
        if (uri == null || !uri.isHierarchical() || !"walletlab".equals(uri.getScheme())) return;
        if ("official-wallet".equals(uri.getHost())) openOfficialWallet();
    }
    private void openOfficialWallet() {
        // Open the telephone dialer only: never place calls or claim a payout result.
        final Intent dial = new Intent(Intent.ACTION_DIAL, Uri.fromParts("tel","*9*7#",null));
        try {
            startActivity(dial);
        } catch (ActivityNotFoundException error) {
            Toast.makeText(this,"اطلب الكود *9*7# من تطبيق الهاتف بخط فودافون",Toast.LENGTH_LONG).show();
        }
    }
    @Override protected void onDestroy() {
        if(web != null) {web.stopLoading();web.destroy();web=null;}
        super.onDestroy();
    }
}
