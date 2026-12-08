package com.miro.roottest;

import android.app.Activity;
import android.graphics.Color;
import android.os.Bundle;
import android.os.Process;
import android.widget.ScrollView;
import android.widget.TextView;

import java.io.BufferedReader;
import java.io.InputStreamReader;

/**
 * 一个最小化的「请求 root」演示 App。
 *
 * 它做的唯一一件事：以 App 身份执行 su，然后把 stdout / stderr / 退出码显示在屏幕上。
 *
 * 目的是观察 KernelSU 的授权行为：
 *   - 未授权时：KernelSU 管理器弹出授权对话框，su 会一直阻塞等你选择
 *   - 授权后：su 返回 uid=0，并把本 App 加入白名单
 *   - 拒绝后：su 立即退出，屏幕上看到拒绝原因
 *
 * 注意：exec 是在后台线程里跑的，因为等待授权时 su 会长时间阻塞。
 */
public class MainActivity extends Activity {

    private TextView out;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);

        out = new TextView(this);
        out.setTextSize(13f);
        out.setPadding(48, 140, 48, 48);
        out.setTextColor(Color.BLACK);
        out.setText("uid=" + Process.myUid() + "\n签名=" + signatureHint() + "\n\n请求 root 中，请注意屏幕…\n");

        ScrollView sv = new ScrollView(this);
        sv.addView(out);
        setContentView(sv);

        new Thread(this::askRoot, "roottest").start();
    }

    private String signatureHint() {
        try {
            android.content.pm.PackageInfo pi =
                    getPackageManager().getPackageInfo(getPackageName(), 0);
            return String.valueOf(pi.signatures != null && pi.signatures.length > 0);
        } catch (Exception e) {
            return "?";
        }
    }

    private void askRoot() {
        StringBuilder sb = new StringBuilder();
        sb.append("uid      = ").append(Process.myUid()).append('\n');
        sb.append("package  = ").append(getPackageName()).append("\n\n");

        // 两种调用方式都试：绝对路径，以及走 PATH 的 su
        String[] commands = {
                "/system/bin/su -c id",
                "su -c id"
        };

        for (String cmd : commands) {
            sb.append("$ ").append(cmd).append('\n');
            long t0 = System.currentTimeMillis();
            try {
                Process p = Runtime.getRuntime().exec(
                        new String[]{"/system/bin/sh", "-c", cmd});

                BufferedReader r = new BufferedReader(new InputStreamReader(p.getInputStream()));
                BufferedReader e = new BufferedReader(new InputStreamReader(p.getErrorStream()));
                String line;
                while ((line = r.readLine()) != null) {
                    sb.append("  ").append(line).append('\n');
                }
                while ((line = e.readLine()) != null) {
                    sb.append("  [err] ").append(line).append('\n');
                }
                int rc = p.waitFor();
                sb.append("  exit=").append(rc)
                  .append("  耗时=").append(System.currentTimeMillis() - t0).append("ms\n\n");
            } catch (Exception ex) {
                sb.append("  [异常] ").append(ex.toString()).append("\n\n");
            }

            final String snapshot = sb.toString();
            runOnUiThread(() -> out.setText(snapshot));
        }

        sb.append("—— 结束 ——\n");
        final String done = sb.toString();
        runOnUiThread(() -> out.setText(done));
    }
}
