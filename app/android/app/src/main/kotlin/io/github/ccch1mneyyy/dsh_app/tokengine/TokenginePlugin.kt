package io.github.ccch1mneyyy.dsh_app.tokengine

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject

/**
 * Tokengine 登录的 Flutter 通道（tokengine/TokengineAuth.kt）：
 *
 * * ``tokengine/auth``（MethodChannel）：``status`` / ``login`` / ``cancel`` /
 *   ``logout`` / ``session``；
 * * ``tokengine/auth/events``（EventChannel）：登录结果
 *   ``{ "event": "result", "ok": bool, "message": String, "models": int }``。
 *
 * ``login`` 只负责启动流程并立刻返回；系统浏览器由原生侧打开，结果经事件流
 * 送回。``session`` 把会话文件（ai_token、relay、模型名单）交给 Dart 侧，
 * 用于把 Tokengine 注册成本机 DSH 的自定义 provider。
 */
class TokenginePlugin : FlutterPlugin {

    private var methods: MethodChannel? = null
    private val mainHandler = Handler(Looper.getMainLooper())

    @Volatile
    private var sink: EventChannel.EventSink? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        val context: Context = binding.applicationContext
        methods = MethodChannel(binding.binaryMessenger, "tokengine/auth").apply {
            setMethodCallHandler { call, result -> handle(call, result, context) }
        }
        EventChannel(binding.binaryMessenger, "tokengine/auth/events").setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    sink = events
                }

                override fun onCancel(arguments: Any?) {
                    sink = null
                }
            },
        )
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        TokengineAuth.cancel()
        methods?.setMethodCallHandler(null)
        methods = null
        sink = null
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result, context: Context) {
        when (call.method) {
            "status" -> result.success(TokengineAuth.accountInfo(context).toFlutterMap())
            "login" -> {
                TokengineAuth.login(
                    context,
                    onAuthorize = { url -> openBrowser(context, url) },
                    onResult = { value ->
                        emit(
                            mapOf(
                                "event" to "result",
                                "ok" to value.ok,
                                "message" to value.message,
                                "models" to value.models,
                            ),
                        )
                    },
                )
                result.success(mapOf("started" to true))
            }
            "cancel" -> {
                TokengineAuth.cancel()
                result.success(null)
            }
            "logout" -> {
                TokengineAuth.logout(context)
                result.success(null)
            }
            "session" -> result.success(TokengineAuth.session(context)?.toFlutterMap())
            else -> result.notImplemented()
        }
    }

    /** 浏览器缺失等失败只影响这次登录：向事件流报错，不崩进程。 */
    private fun openBrowser(context: Context, url: String) {
        runCatching {
            context.startActivity(
                Intent(Intent.ACTION_VIEW, Uri.parse(url)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            )
        }.onFailure { error ->
            emit(
                mapOf("event" to "result", "ok" to false, "message" to (error.message ?: "无法打开浏览器"), "models" to 0),
            )
        }
    }

    private fun emit(event: Map<String, Any?>) {
        mainHandler.post { sink?.success(event) }
    }
}

/** org.json → Flutter 标准通道的 Map/List/基本类型，无自定义类型跨通道。 */
fun JSONObject.toFlutterMap(): Map<String, Any?> {
    val out = LinkedHashMap<String, Any?>()
    for (key in keys()) {
        out[key] = when (val value = opt(key)) {
            is JSONObject -> value.toFlutterMap()
            is JSONArray -> value.toFlutterList()
            JSONObject.NULL -> null
            else -> value
        }
    }
    return out
}

fun JSONArray.toFlutterList(): List<Any?> =
    (0 until length()).map { index ->
        when (val value = opt(index)) {
            is JSONObject -> value.toFlutterMap()
            is JSONArray -> value.toFlutterList()
            JSONObject.NULL -> null
            else -> value
        }
    }
