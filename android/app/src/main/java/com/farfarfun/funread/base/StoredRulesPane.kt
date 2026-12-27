package com.farfarfun.funread.base

import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.api.DefaultRules
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.lib.theme.bottomBackground
import com.farfarfun.funread.lib.theme.getPrimaryDisabledTextColor
import com.farfarfun.funread.lib.theme.getPrimaryTextColor
import com.farfarfun.funread.ui.association.ImportDictRuleDialog
import com.farfarfun.funread.ui.association.ImportTxtTocRuleDialog
import com.farfarfun.funread.ui.book.toc.rule.TxtTocRuleDialog
import com.farfarfun.funread.ui.book.toc.rule.TxtTocRuleEditDialog
import com.farfarfun.funread.ui.dict.rule.DictRuleEditDialog
import com.farfarfun.funread.ui.file.HandleFileContract
import com.farfarfun.funread.ui.qrcode.QrCodeResult
import com.farfarfun.funread.utils.ColorUtils
import com.farfarfun.funread.utils.launch
import com.farfarfun.funread.utils.showDialogFragment
import com.farfarfun.funread.utils.showHelp
import com.farfarfun.funread.utils.toastOnUi
import io.flutter.embedding.android.RenderMode
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

abstract class StoredRulesPane(private val toc: Boolean, private val picker: Boolean = false) : ReaderPane("rules") {
    private val table = if (toc) "txtTocRules" else "dictRules"
    private val dialog get() = parentFragment as? TxtTocRuleDialog

    init {
        if (!picker) requireArguments().putBoolean(ARG_SHOULD_DELAY_FIRST_ANDROID_VIEW_DRAW, true)
    }

    override fun getRenderMode() = RenderMode.surface
    override fun shouldAttachEngineToActivity() = !picker

    private fun importRules(source: String) {
        showDialogFragment(if (toc) ImportTxtTocRuleDialog(source) else ImportDictRuleDialog(source))
    }

    private val qr = registerForActivityResult(QrCodeResult()) { it?.let(::importRules) }
    private val document = registerForActivityResult(HandleFileContract()) {
        it.uri?.let { uri -> importRules(uri.toString()) }
    }
    private val export = registerForActivityResult(HandleFileContract()) {
        it.uri?.let { uri -> exportPath(requireContext(), uri.toString()).show(this) }
    }

    override val labels = mapOf(
        "inverse" to R.string.revert_selection, "main" to R.string.delete, "enable" to R.string.enable,
        "edit" to R.string.edit, "more" to R.string.more_menu, "top" to R.string.to_top,
        "bottom" to R.string.to_bottom, "all" to R.string.select_all_count,
        "clearAll" to R.string.select_cancel_count
    )

    override fun settings() = with(requireContext()) {
        val light = ColorUtils.isColorLight(bottomBackground)
        mapOf(
            "stored" to table, "picker" to picker, "toc" to toc,
            "regex" to dialog?.arguments?.getString("tocRegex").orEmpty(),
            "hasRegex" to (dialog?.arguments?.getString("tocRegex") != null),
            "edit" to drawableBytes(R.drawable.ic_edit),
            "delete" to drawableBytes(if (picker) R.drawable.ic_clear_all else R.drawable.ic_outline_delete),
            "bottom" to bottomBackground, "bottomText" to getPrimaryTextColor(light),
            "disabled" to getPrimaryDisabledTextColor(light),
            "ruleTitle" to getString(if (toc) R.string.txt_toc_rule else R.string.dict_rule),
            "overflow" to getString(androidx.appcompat.R.string.abc_action_menu_overflow_description),
            "addRule" to 0,
            "ruleActions" to listOf(if (toc) R.string.add else R.string.create, R.string.import_local,
                R.string.import_on_line, R.string.import_by_qr_code, R.string.import_default_rule, R.string.help)
                .mapIndexed { i, label -> i to getString(label) }.toMap(),
            "menu" to mapOf(0 to getString(R.string.enable_selection), 1 to getString(R.string.disable_selection),
                2 to getString(R.string.export_selection))
        )
    }

    private fun edit(id: String?) {
        showDialogFragment(if (toc) TxtTocRuleEditDialog(id?.toLong())
            else if (id == null) DictRuleEditDialog() else DictRuleEditDialog(id))
    }

    private var watching = false
    override suspend fun handle(call: MethodCall): Any? {
        when (call.method) {
            "store" -> {
                if (!watching) {
                    watching = true
                    lifecycleScope.launch {
                        appDb.changes(table, emitInitialState = false).collect { channel.invokeMethod("reload", null) }
                    }
                }
                return withContext(IO) { appDb.readHandle() }
            }
            "change" -> {
                val change = requireNotNull(call.argument<Map<String, Any>>("change"))
                val name = call.argument<String>("name")
                if (change["action"] == "delete" && (toc || name != null)) {
                    requireActivity().confirmRemoval(name) {
                        if (isAdded) lifecycleScope.launch {
                            try {
                                withContext(IO) { appDb.changeRules(table, change) }
                            } catch (e: CancellationException) {
                                throw e
                            } catch (e: Exception) {
                                AppLog.put("删除规则出错", e)
                                context?.toastOnUi(e.localizedMessage)
                            }
                        }
                    }
                } else withContext(IO) { appDb.changeRules(table, change) }
            }
            "edit" -> edit(requireNotNull(call.argument<String>("id")))
            "back" -> if (!picker) requireActivity().finish()
            "chosen" -> dialog?.selectedName = call.argument<String>("name")
            "cancelRule" -> dialog?.dismissAllowingStateLoss()
            "acceptRule" -> dialog?.acceptRule(requireNotNull(call.argument<String>("rule")))
            "export" -> if (!picker) export.launch {
                mode = HandleFileContract.EXPORT
                val name = if (toc) "exportTxtTocRule.json" else "exportDictRule.json"
                fileData = HandleFileContract.FileData(name, requireNotNull(call.argument<ByteArray>("data")), "application/json")
            }
            "ruleAction" -> when (call.argument<Int>("item")) {
                0 -> edit(null)
                1 -> document.launch {
                    mode = HandleFileContract.FILE
                    allowExtensions = arrayOf("txt", "json")
                }
                2 -> onlineImport(if (toc) "tocRuleUrl" else "dictRuleUrls", ::importRules).show(this)
                3 -> qr.launch()
                4 -> withContext(IO) { (if (toc) DefaultRules.Toc else DefaultRules.Dictionary).install() }
                5 -> showHelp(if (toc) "txtTocRuleHelp" else "dictRuleHelp")
            }
        }
        return null
    }
}
