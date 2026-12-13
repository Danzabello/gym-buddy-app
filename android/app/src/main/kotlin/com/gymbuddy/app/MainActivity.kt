package com.gymbuddy.app

import android.os.Build
import android.os.Bundle
import android.view.WindowInsets
import android.view.WindowInsetsAnimation
import io.flutter.embedding.android.FlutterActivity

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Phantom keyboard space after an app switch (flutter/flutter#197777):
        // re-apply insets when an IME animation ends.
        // Remove once flutter/flutter#191453 is in our stable Flutter.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val decor = window.decorView
            decor.setWindowInsetsAnimationCallback(
                object : WindowInsetsAnimation.Callback(DISPATCH_MODE_CONTINUE_ON_SUBTREE) {
                    override fun onProgress(
                        insets: WindowInsets,
                        runningAnimations: MutableList<WindowInsetsAnimation>,
                    ): WindowInsets = insets

                    override fun onEnd(animation: WindowInsetsAnimation) {
                        if (animation.typeMask and WindowInsets.Type.ime() != 0) {
                            decor.post { decor.requestApplyInsets() }
                        }
                    }
                },
            )
        }
    }
}
