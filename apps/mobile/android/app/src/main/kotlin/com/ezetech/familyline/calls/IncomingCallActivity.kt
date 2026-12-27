package com.ezetech.familyline.calls

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.res.ColorStateList
import android.graphics.Color
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Bundle
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import android.widget.ImageButton
import android.widget.LinearLayout
import android.widget.TextView
import androidx.annotation.ColorRes
import androidx.core.content.ContextCompat
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import com.ezetech.familyline.R

/**
 * The full-screen ring. Not a Flutter screen, because Flutter takes seconds to
 * start in a closed app and the phone is already ringing.
 */
class IncomingCallActivity : Activity() {
    private var callId: String? = null
    private lateinit var nameView: TextView
    private lateinit var kindView: TextView
    private val closeIfOver = { if (CallManager.ringingCall(callId) == null) finish() }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        CallManager.init(this)
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O_MR1) {
            @Suppress("DEPRECATION")
            window.addFlags(
                WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                    WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON,
            )
        }
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        setContentView(buildLayout())
        CallManager.observe(closeIfOver)
        handle(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handle(intent)
    }

    override fun onDestroy() {
        CallManager.stopObserving(closeIfOver)
        super.onDestroy()
    }

    private fun handle(intent: Intent) {
        callId = intent.getStringExtra(CallNotifications.EXTRA_CALL_ID)
        val call = CallManager.ringingCall(callId) ?: return finish()
        if (intent.getBooleanExtra(EXTRA_ANSWER, false)) return answer()
        nameView.text = call.callerName
        kindView.text = if (call.video) "Incoming video call" else "Incoming voice call"
    }

    private fun answer() {
        val callId = callId ?: return
        packageManager.getLaunchIntentForPackage(packageName)?.let(::startActivity)
        CallManager.answer(callId) // Also closes this screen.
    }

    private fun buildLayout(): View {
        nameView = text(32f, Color.WHITE)
        kindView = text(18f, 0xB3FFFFFF.toInt())
        val buttons =
            LinearLayout(this).apply {
                addView(button("Decline", R.color.call_decline, 135f) { callId?.let { CallManager.hangUp(it) } }, half())
                addView(button("Answer", R.color.call_answer, 0f) { answer() }, half())
            }
        return LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(ContextCompat.getColor(context, R.color.call_background))
            addView(space(1f))
            addView(nameView, fullWidth())
            addView(kindView, fullWidth())
            addView(space(2f))
            addView(buttons, fullWidth())
            ViewCompat.setOnApplyWindowInsetsListener(this) { view, insets ->
                val bars =
                    insets.getInsets(
                        WindowInsetsCompat.Type.systemBars() or
                            WindowInsetsCompat.Type.displayCutout(),
                    )
                view.setPadding(
                    bars.left + dp(24),
                    bars.top + dp(24),
                    bars.right + dp(24),
                    bars.bottom + dp(48),
                )
                insets
            }
        }
    }

    private fun text(size: Float, color: Int) =
        TextView(this).apply {
            textSize = size
            setTextColor(color)
            gravity = Gravity.CENTER
            setPadding(0, dp(6), 0, dp(6))
        }

    private fun button(
        label: String,
        @ColorRes color: Int,
        turn: Float,
        onClick: () -> Unit,
    ) = LinearLayout(this).apply {
        orientation = LinearLayout.VERTICAL
        gravity = Gravity.CENTER_HORIZONTAL
        val round =
            ImageButton(context).apply {
                setImageResource(R.drawable.ic_notification)
                imageTintList = ColorStateList.valueOf(Color.WHITE)
                scaleType = android.widget.ImageView.ScaleType.FIT_CENTER
                rotation = turn
                setPadding(dp(22), dp(22), dp(22), dp(22))
                background =
                    GradientDrawable().apply {
                        shape = GradientDrawable.OVAL
                        setColor(ContextCompat.getColor(context, color))
                    }
                contentDescription = label
                setOnClickListener { onClick() }
            }
        addView(round, LinearLayout.LayoutParams(dp(76), dp(76)))
        addView(text(16f, Color.WHITE).apply { text = label })
    }

    private fun space(weight: Float) =
        View(this).apply { layoutParams = LinearLayout.LayoutParams(1, 0, weight) }

    private fun half() =
        LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)

    private fun fullWidth() =
        LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT,
            LinearLayout.LayoutParams.WRAP_CONTENT,
        )

    private fun dp(value: Int) = (value * resources.displayMetrics.density).toInt()

    companion object {
        private const val EXTRA_ANSWER = "answer"

        fun intent(context: Context, callId: String, answer: Boolean): Intent =
            Intent(context, IncomingCallActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                .putExtra(CallNotifications.EXTRA_CALL_ID, callId)
                .putExtra(EXTRA_ANSWER, answer)
    }
}
