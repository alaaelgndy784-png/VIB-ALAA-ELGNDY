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
import java.util.Locale;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;

/** Local training app. No internet or SMS permission; opens a clearly labelled test-message draft only. */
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
        // Allow only the offline app's test-SMS composer; no backend, custom message, or direct sending.
        if (uri == null || !uri.isHierarchical() || !"walletlab".equals(uri.getScheme()) || !"test-sms".equals(uri.getHost())) return;
        final String phone = uri.getQueryParameter("phone");
        if (phone == null || !phone.matches("01[0125][0-9]{8}")) return;
        final String rawCents = uri.getQueryParameter("cents");
        if (rawCents == null || !rawCents.matches("[1-9][0-9]{0,5}")) return;
        final int cents = Integer.parseInt(rawCents);
        if (cents > 500000) return;
        final String points = String.format(Locale.US,"%d.%02d",cents/100,cents%100);
        final String body = "محاكاة تدريبية فقط — تمت محاكاة استلام " + points + " نقطة تدريبية افتراضية من تطبيق محفظتي. هذه ليست معاملة مالية أو إيصال دفع؛ لم يتم تحويل أو استلام أي أموال حقيقية.";
        final Intent compose = new Intent(Intent.ACTION_SENDTO, Uri.fromParts("smsto",phone,null));
        compose.putExtra("sms_body",body);
        try {
            startActivity(compose);
        } catch (ActivityNotFoundException error) {
            Toast.makeText(this,"لا يوجد تطبيق رسائل لفتح مسودة رسالة الاختبار",Toast.LENGTH_LONG).show();
        }
    }
    @Override protected void onDestroy() {
        if(web != null) {web.stopLoading();web.destroy();web=null;}
        super.onDestroy();
    }
}
