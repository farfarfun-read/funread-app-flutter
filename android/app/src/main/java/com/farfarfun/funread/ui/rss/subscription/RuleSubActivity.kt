package com.farfarfun.funread.ui.rss.subscription

import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderFlutterActivity
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.api.currentSubscription
import com.farfarfun.funread.api.deleteSubscription
import com.farfarfun.funread.api.moveSubscription
import com.farfarfun.funread.api.ruleSubscriptionChanges
import com.farfarfun.funread.api.ruleSubscriptions
import com.farfarfun.funread.api.saveSubscription
import com.farfarfun.funread.data.entities.RuleSub
import com.farfarfun.funread.ui.association.ImportBookSourceDialog
import com.farfarfun.funread.ui.association.ImportReplaceRuleDialog
import com.farfarfun.funread.ui.association.ImportRssSourceDialog
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.Dispatchers.Main
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

class RuleSubActivity : ReaderFlutterActivity("subscriptions") {
    override val labels = mapOf(
        "title" to R.string.rule_subscription, "empty" to R.string.rule_sub_empty_msg,
        "add" to R.string.add, "edit" to R.string.edit, "more" to R.string.more_menu,
        "name" to R.string.name, "type" to R.string.book_type
    )
    private val types by lazy { resources.getStringArray(R.array.rule_type) }
    override fun settings() = mapOf(
        "types" to types.toList(),
        "add" to drawableBytes(R.drawable.ic_add),
        "edit" to drawableBytes(R.drawable.ic_edit),
        "more" to drawableBytes(R.drawable.ic_more_vert)
    )

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        lifecycleScope.launch {
            ruleSubscriptionChanges().collect { channel.invokeMethod("changed", null) }
        }
    }

    override suspend fun handle(call: MethodCall): Any? = withContext(IO) {
        if (call.method == "all") return@withContext ruleSubscriptions().map {
            mapOf("id" to it.id, "name" to it.name, "url" to it.url, "type" to it.type)
        }
        val id = call.argument<Number>("id")?.toLong()
        val before = call.argument<Map<String, Any>>("before")?.let {
            require((it["id"] as Number).toLong() == id)
            RuleSub(requireNotNull(id), it["name"] as String, it["url"] as String, it["type"] as Int)
        }
        when (call.method) {
            "open" -> {
                val item = currentSubscription(requireNotNull(before))
                withContext(Main) {
                    val dialog = when (item.type) {
                        0 -> ImportBookSourceDialog(item.url)
                        1 -> ImportRssSourceDialog(item.url)
                        2 -> ImportReplaceRuleDialog(item.url)
                        else -> error("未知订阅类型")
                    }
                    dialog.show(supportFragmentManager, dialog::class.simpleName)
                }
            }
            "delete" -> deleteSubscription(requireNotNull(before))
            "save" -> {
                require((id == null) == (before == null))
                saveSubscription(before, requireNotNull(call.argument<String>("name")),
                    requireNotNull(call.argument<String>("url")), requireNotNull(call.argument<Int>("type")))
            }
            "move" -> moveSubscription(
                requireNotNull(call.argument<List<Number>>("order")).map { it.toLong() },
                requireNotNull(id), requireNotNull(call.argument<Number>("target")).toLong()
            )
            else -> error("Unknown subscription action")
        }
        null
    }
}
