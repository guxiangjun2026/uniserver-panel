package com.example.unipanel;

import android.app.Activity;
import android.app.AlertDialog;
import android.app.DownloadManager;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.DialogInterface;
import android.content.Intent;
import android.content.IntentFilter;
import android.content.SharedPreferences;
import android.database.Cursor;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Environment;
import android.webkit.DownloadListener;
import android.webkit.JavascriptInterface;
import android.webkit.ValueCallback;
import android.webkit.WebChromeClient;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.EditText;
import android.widget.Toast;

public class MainActivity extends Activity {
    private WebView web;
    private ValueCallback<Uri[]> filePathCallback;
    private static final int REQUEST_FILE = 1001;

    // 默认服务器地址（首次可弹框修改）
    private static final String DEFAULT_SERVER = "http://103.250.173.165:9900";
    private static final String PREF_NAME = "unipanel_conf";
    private static final String KEY_SERVER = "server";
    private SharedPreferences pref;
    private String server = "";

    private DownloadManager dm;
    private BroadcastReceiver downloadDone;
    private long lastDownloadId = -1;
    private String lastDownloadName = "";
    private long lastBackPress = 0;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        pref = getSharedPreferences(PREF_NAME, MODE_PRIVATE);
        server = pref.getString(KEY_SERVER, "");

        web = new WebView(this);
        setContentView(web);

        WebSettings s = web.getSettings();
        s.setJavaScriptEnabled(true);
        s.setDomStorageEnabled(true);
        s.setAllowFileAccess(true);
        s.setLoadWithOverviewMode(true);
        s.setUseWideViewPort(true);
        s.setUserAgentString(s.getUserAgentString() + " UniPanel/1.0");

        // JS 桥：面板页可调用更换服务器
        web.addJavascriptInterface(new Object() {
            @JavascriptInterface
            public void changeServer() {
                runOnUiThread(new Runnable() {
                    @Override public void run() { showServerDialog(); }
                });
            }
        }, "UniPanel");

        web.setWebViewClient(new WebViewClient() {
            @Override
            public void onPageFinished(WebView view, String url) {
                view.evaluateJavascript(INJECT_BTN, null);
            }
        });
        web.setWebChromeClient(new WebChromeClient() {
            @Override
            public boolean onShowFileChooser(WebView wv, ValueCallback<Uri[]> cb, FileChooserParams params) {
                if (filePathCallback != null) filePathCallback.onReceiveValue(null);
                filePathCallback = cb;
                Intent intent = params.createIntent();
                intent.putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true);
                try {
                    startActivityForResult(Intent.createChooser(intent, "选择文件"), REQUEST_FILE);
                } catch (Exception e) {
                    filePathCallback.onReceiveValue(null);
                    filePathCallback = null;
                }
                return true;
            }
        });

        dm = (DownloadManager) getSystemService(DOWNLOAD_SERVICE);

        downloadDone = new BroadcastReceiver() {
            @Override
            public void onReceive(Context ctx, Intent intent) {
                long id = intent.getLongExtra(DownloadManager.EXTRA_DOWNLOAD_ID, -1);
                if (id != lastDownloadId) return;
                DownloadManager.Query q = new DownloadManager.Query();
                q.setFilterById(id);
                Cursor c = dm.query(q);
                if (c != null && c.moveToFirst()) {
                    int status = c.getInt(c.getColumnIndex(DownloadManager.COLUMN_STATUS));
                    if (status == DownloadManager.STATUS_SUCCESSFUL) {
                        String name = lastDownloadName;
                        if (name == null || !name.toLowerCase().endsWith(".apk")) {
                            c.close();
                            return;
                        }
                        Toast.makeText(MainActivity.this, "下载完成，正在安装：" + name, Toast.LENGTH_LONG).show();
                        installApk(name);
                    } else {
                        Toast.makeText(MainActivity.this, "下载失败（状态 " + status + "）", Toast.LENGTH_LONG).show();
                    }
                }
                if (c != null) c.close();
            }
        };
        registerReceiver(downloadDone, new IntentFilter(DownloadManager.ACTION_DOWNLOAD_COMPLETE));

        web.setDownloadListener(new DownloadListener() {
            @Override
            public void onDownloadStart(String url, String userAgent, String contentDisposition,
                                        String mimeType, long contentLength) {
                try {
                    String name = parseName(contentDisposition, url);
                    DownloadManager.Request req = new DownloadManager.Request(Uri.parse(url));
                    req.setTitle(name);
                    req.setDescription("正在下载到 下载/服务器面板/");
                    req.setDestinationInExternalPublicDir(Environment.DIRECTORY_DOWNLOADS, "服务器面板/" + name);
                    req.setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED);
                    req.allowScanningByMediaScanner();
                    lastDownloadId = dm.enqueue(req);
                    lastDownloadName = name;
                    Toast.makeText(MainActivity.this, "开始下载：" + name, Toast.LENGTH_SHORT).show();
                } catch (Exception e) {
                    Toast.makeText(MainActivity.this, "下载失败：" + e.getMessage(), Toast.LENGTH_SHORT).show();
                }
            }
        });

        // 首次使用弹框；否则直接加载已保存地址
        if (server == null || server.isEmpty()) {
            showServerDialog();
        } else {
            loadServer(server);
        }
    }

    // 页面加载后注入"换服务器"悬浮按钮（幂等）
    private static final String INJECT_BTN =
        "(function(){" +
        "if(document.getElementById('__uniSwitch'))return;" +
        "var b=document.createElement('div');" +
        "b.id='__uniSwitch';b.textContent='⇄ 换服务器';" +
        "b.style.cssText='position:fixed;right:10px;top:62px;z-index:9999;background:rgba(59,130,246,.92);color:#fff;padding:7px 11px;border-radius:20px;font-size:12px;box-shadow:0 2px 9px rgba(0,0,0,.45);cursor:pointer';" +
        "b.onclick=function(){window.UniPanel.changeServer()};" +
        "document.body.appendChild(b);" +
        "})()";

    private void showServerDialog() {
        final EditText et = new EditText(this);
        et.setSingleLine(true);
        et.setHint("http://服务器IP 或 域名");
        et.setText((server == null || server.isEmpty()) ? DEFAULT_SERVER : server);
        et.setSelection(et.getText().length());
        new AlertDialog.Builder(this)
            .setTitle("连接服务器")
            .setMessage("输入用一键脚本部署的服务器地址，token 由面板自动加载")
            .setView(et)
            .setCancelable(false)
            .setPositiveButton("连接", new DialogInterface.OnClickListener() {
                @Override public void onClick(DialogInterface d, int w) {
                    String u = et.getText().toString().trim();
                    if (u.isEmpty()) u = DEFAULT_SERVER;
                    server = normalize(u);
                    pref.edit().putString(KEY_SERVER, server).apply();
                    loadServer(server);
                }
            })
            .show();
    }

    // 规范化：补协议、去尾斜杠、补 /__panel/
    private String normalize(String u) {
        if (!u.startsWith("http://") && !u.startsWith("https://")) u = "http://" + u;
        while (u.endsWith("/")) u = u.substring(0, u.length() - 1);
        if (!u.endsWith("/__panel")) {
            int idx = u.indexOf("/__panel");
            u = (idx >= 0) ? u.substring(0, idx + 8) : u + "/__panel";
        }
        return u + "/";
    }

    private void loadServer(String u) {
        web.loadUrl(u);
        Toast.makeText(this, "连接 " + u, Toast.LENGTH_SHORT).show();
    }

    private String parseName(String cd, String url) {
        if (cd != null) {
            int i = cd.indexOf("filename*=UTF-8''");
            if (i >= 0) {
                try {
                    return java.net.URLDecoder.decode(
                            cd.substring(i + "filename*=UTF-8''".length()).trim(), "UTF-8");
                } catch (Exception ignored) {}
            }
            int j = cd.indexOf("filename=\"");
            if (j >= 0) {
                int k = cd.indexOf('"', j + 10);
                if (k > j) return cd.substring(j + 10, k);
            }
        }
        try {
            String p = Uri.parse(url).getQueryParameter("path");
            if (p != null && !p.isEmpty()) {
                String[] seg = p.split("/");
                return java.net.URLDecoder.decode(seg[seg.length - 1], "UTF-8");
            }
        } catch (Exception ignored) {}
        return "download.bin";
    }

    private void installApk(String name) {
        try {
            Uri uri = FmFileProvider.uriFor(name);
            Intent intent = new Intent(Intent.ACTION_VIEW);
            intent.setDataAndType(uri, "application/vnd.android.package-archive");
            intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION | Intent.FLAG_ACTIVITY_NEW_TASK);
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !getPackageManager().canRequestPackageInstalls()) {
                Toast.makeText(this, "请允许「安装未知应用」权限后重试", Toast.LENGTH_LONG).show();
                return;
            }
            startActivity(intent);
        } catch (Exception e) {
            Toast.makeText(this, "无法打开安装：" + e.getMessage(), Toast.LENGTH_LONG).show();
        }
    }

    @Override
    protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
        if (requestCode != REQUEST_FILE || filePathCallback == null) return;
        Uri[] results = null;
        if (resultCode == RESULT_OK && data != null) {
            if (data.getClipData() != null) {
                int n = data.getClipData().getItemCount();
                results = new Uri[n];
                for (int i = 0; i < n; i++) results[i] = data.getClipData().getItemAt(i).getUri();
            } else if (data.getData() != null) {
                results = new Uri[]{ data.getData() };
            }
        }
        filePathCallback.onReceiveValue(results);
        filePathCallback = null;
    }

    @Override
    public void onBackPressed() {
        web.evaluateJavascript(
            "(function(){try{return window.onAndroidBack?window.onAndroidBack():false}catch(e){return false}})()",
            new ValueCallback<String>() {
                @Override
                public void onReceiveValue(String value) {
                    boolean handled = "true".equals(value);
                    if (handled) return;
                    if (web.canGoBack()) { web.goBack(); return; }
                    long now = System.currentTimeMillis();
                    if (now - lastBackPress < 2000) {
                        MainActivity.this.finish();
                    } else {
                        lastBackPress = now;
                        Toast.makeText(MainActivity.this, "再按一次退出", Toast.LENGTH_SHORT).show();
                    }
                }
            });
    }

    @Override
    protected void onDestroy() {
        if (downloadDone != null) unregisterReceiver(downloadDone);
        super.onDestroy();
    }
}
