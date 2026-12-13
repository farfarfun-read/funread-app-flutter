package com.farfarfun.funread.ui.rss.subscription

import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderFlutterActivity
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.RuleSub
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.ui.association.ImportBookSourceDialog
import com.farfarfun.funread.ui.association.ImportReplaceRuleDialog
import com.farfarfun.funread.ui.association.ImportRssSourceDialog
import com.farfarfun.funread.utils.toastOnUi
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
            appDb.ruleSubDao.flowAll().collect { channel.invokeMethod("changed", null) }
        }
    }

    override suspend fun handle(call: MethodCall): Any? = withContext(IO) {
        val dao = appDb.ruleSubDao
        val rows = dao.all
        if (call.method == "all") return@withContext rows.map {
            mapOf("id" to it.id, "name" to it.name, "url" to it.url, "type" to it.type)
        }
        val id = call.argument<Number>("id")?.toLong()
        val item = if (id != null) rows.find { it.id == id } ?: return@withContext null
            else RuleSub(customOrder = dao.maxOrder + 1)
        when (call.method) {
            "open" -> withContext(Main) {
                val dialog = when (item.type) {
                    0 -> ImportBookSourceDialog(item.url)
                    1 -> ImportRssSourceDialog(item.url)
                    2 -> ImportReplaceRuleDialog(item.url)
                    else -> return@withContext
                }
                dialog.show(supportFragmentManager, dialog::class.simpleName)
            }
            "delete" -> dao.delete(item)
            "save" -> {
                val url = requireNotNull(call.argument<String>("url"))
                val type = requireNotNull(call.argument<Int>("type"))
                require(type in types.indices)
                val other = dao.findByUrl(url)
                if (other != null && other.id != item.id) {
                    toastOnUi("${getString(R.string.url_already)}(${other.name})")
                } else {
                    dao.insert(item.copy(url = url, name = requireNotNull(call.argument<String>("name")), type = type))
                }
            }
            "move" -> {
                val target = requireNotNull(call.argument<Number>("target")).toLong()
                val to = rows.indexOfFirst { it.id == target }
                if (to < 0) return@withContext null
                val orders = IntArray(rows.size) { rows[it].customOrder }
                val moved = checkNotNull(NativeCore.moveOrders(orders, rows.indexOf(item), to))
                val changes = rows.mapIndexedNotNull { i, row ->
                    if (orders[i] == moved[i]) null else row.copy(customOrder = moved[i])
                }
                if (changes.isNotEmpty()) dao.update(*changes.toTypedArray())
            }
            else -> error("Unknown subscription action")
        }
        null
    }
}
