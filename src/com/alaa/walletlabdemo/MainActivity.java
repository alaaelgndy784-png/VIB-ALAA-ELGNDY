package com.alaa.walletlabdemo;

import android.app.Activity;
import android.app.AlertDialog;
import java.util.Locale;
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

/** Local training notes, fixed training SMS drafts and official dialer handoff. No messaging, Internet or call permissions. */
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
        // Only explicitly allowed user-initiated actions.
        if (uri == null || !uri.isHierarchical() || !"walletlab".equals(uri.getScheme())) return;
        if ("official-wallet".equals(uri.getHost())) openOfficialWallet();
        else if ("training-note".equals(uri.getHost())) previewTrainingNote(uri);
    }
    private void previewTrainingNote(Uri uri) {
        final String recipient = uri.getQueryParameter("recipient");
        final String centsText = uri.getQueryParameter("cents");
        final String kind = uri.getQueryParameter("kind");
        if (recipient == null || !recipient.matches("01[0125]\\d{8}") ||
                centsText == null || !centsText.matches("[1-9]\\d{0,7}")) return;
        final int cents = Integer.parseInt(centsText);
        if (cents > 10000000) return;
        final String note;
        if ("review".equals(kind)) note = "يرجى مراجعة نموذج التدريب.";
        else if ("contact".equals(kind)) note = "يرجى التواصل بشأن تجربة التطبيق.";
        else return;
        final String amount = String.format(Locale.US, "%,d.%02d", cents / 100, cents % 100);
        // Construct a fixed, clearly marked non-payment note natively. Never forward free text.
        final String body = "ملاحظة تدريبية من تطبيق محفظتي (ليست إيصال دفع).\n"
                + note + "\nمبلغ المحاكاة: " + amount + " جنيه.\n"
                + "لم يتم تحويل أو استلام أي أموال حقيقية.";
        new AlertDialog.Builder(this).setTitle("مراجعة ملاحظة تدريبية")
                .setMessage("الرقم: " + recipient + "\n\n" + body)
                .setNegativeButton("إلغاء", null)
                .setPositiveButton("فتح تطبيق الرسائل", (dialog, which) -> {
                    Intent draft = new Intent(Intent.ACTION_SENDTO, Uri.fromParts("smsto", recipient, null));
                    draft.putExtra("sms_body", body);
                    try { startActivity(draft); }
                    catch (ActivityNotFoundException error) {
                        Toast.makeText(this, "لا يوجد تطبيق رسائل متاح.", Toast.LENGTH_LONG).show();
                    }
                }).show();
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
