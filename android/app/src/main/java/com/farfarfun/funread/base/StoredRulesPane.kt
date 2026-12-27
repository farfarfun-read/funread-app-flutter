package com.farfarfun.funread.base

import android.app.Activity
import androidx.activity.result.contract.ActivityResultContracts
import com.farfarfun.funread.api.ContentRules
import com.farfarfun.funread.ui.association.ImportReplaceRuleDialog
import com.farfarfun.funread.ui.replace.GroupManageDialog
import com.farfarfun.funread.ui.replace.edit.ReplaceEditActivity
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

abstract class StoredRulesPane(private val table: String, private val picker: Boolean = false) : ReaderPane("rules") {
    private val toc = table == "txtTocRules"
    private val replacements = table == "replace_rules"
    private val writes = IO.limitedParallelism(1)

    private val dialog get() = parentFragment as? TxtTocRuleDialog

    init {
        if (!picker) requireArguments().putBoolean(ARG_SHOULD_DELAY_FIRST_ANDROID_VIEW_DRAW, true)
    }

    override fun getRenderMode() = RenderMode.surface
    override fun shouldAttachEngineToActivity() = !picker

    private fun importRules(source: String) {
        when {
            replacements -> showDialogFragment(ImportReplaceRuleDialog(source))
            toc -> showDialogFragment(ImportTxtTocRuleDialog(source))
            else -> showDialogFragment(ImportDictRuleDialog(source))
        }
    }

    private val editor = registerForActivityResult(ActivityResultContracts.StartActivityForResult()) {
        if (it.resultCode == Activity.RESULT_OK) activity?.setResult(Activity.RESULT_OK)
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
    ) + if (replacements) mapOf("group" to R.string.group, "clear" to R.string.clear, "noGroup" to R.string.no_group)
        else emptyMap()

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
            "overflow" to getString(androidx.appcompat.R.string.abc_action_menu_overflow_description),
            "addRule" to 0,
            "ruleActions" to buildMap {
                put(0, getString(when {
                    replacements -> R.string.add_replace_rule
                    toc -> R.string.add
                    else -> R.string.create
                }))
                put(1, getString(R.string.import_local))
                put(2, getString(R.string.import_on_line))
                put(3, getString(R.string.import_by_qr_code))
                if (!replacements) put(4, getString(R.string.import_default_rule))
                put(5, getString(R.string.help))
            },
            "menu" to buildMap {
                put(0, getString(R.string.enable_selection))
                put(1, getString(R.string.disable_selection))
                if (replacements) {
                    put(3, getString(R.string.selection_to_top))
                    put(4, getString(R.string.selection_to_bottom))
                }
                put(2, getString(R.string.export_selection))
            }
        ) + if (replacements) mapOf(
            "hint" to getString(R.string.replace_purify_search),
            "groupLabel" to getString(R.string.menu_action_group),
            "groupActions" to mapOf(6 to getString(R.string.group_manage), 7 to getString(R.string.no_group))
        ) else mapOf("ruleTitle" to getString(if (toc) R.string.txt_toc_rule else R.string.dict_rule))
    }

    private fun edit(id: String?) {
        if (replacements) {
            editor.launch(ReplaceEditActivity.startIntent(requireContext(), id?.toLong()))
            return
        }
        showDialogFragment(if (toc) TxtTocRuleEditDialog(id?.toLong())
            else if (id == null) DictRuleEditDialog() else DictRuleEditDialog(id))
    }

    private suspend fun change(draft: Map<String, Any?>) = withContext<Unit>(writes) {
        if (replacements) {
            val rows = draft["rows"] as List<*>
            when (draft["action"]) {
                "move" -> appDb.changeRules("orderReplacements", rows, draft["renumber"])
                "top", "bottom" -> appDb.changeRules("moveReplacements", rows, draft["action"] == "top",
                    if (draft["batch"] == true) 2 else 1)
                "enable" -> appDb.changeRules("enableReplacements", rows, draft["enabled"])
                "delete" -> appDb.changeRules("deleteReplacements", rows, null)
                else -> error("Unknown rule action")
            }
            ContentRules.invalidate()
        } else appDb.changeRules(table, draft)
    }

    private var watching = false
    override suspend fun handle(call: MethodCall): Any? {
        when (call.method) {
            "store" -> {
                if (!watching) {
                    watching = true
                    lifecycleScope.launch {
                        appDb.changes(table, emitInitialState = false).collect {
                            if (replacements) activity?.setResult(Activity.RESULT_OK)
                            channel.invokeMethod("reload", null)
                        }
                    }
                }
                return withContext(IO) { appDb.readHandle() }
            }
            "change" -> {
                val draft = requireNotNull(call.argument<Map<String, Any?>>("change"))
                val name = call.argument<String>("name")
                if (draft["action"] == "delete" && (toc || replacements || name != null)) {
                    requireActivity().confirmRemoval(name) {
                        if (isAdded) lifecycleScope.launch {
                            try {
                                change(draft)
                            } catch (e: CancellationException) {
                                throw e
                            } catch (e: Exception) {
                                AppLog.put("删除规则出错", e)
                                context?.toastOnUi(e.localizedMessage)
                            }
                        }
                    }
                } else change(draft)
            }
            "edit" -> edit(requireNotNull(call.argument<String>("id")))
            "back" -> if (!picker) requireActivity().finish()
            "chosen" -> dialog?.selectedName = call.argument<String>("name")
            "cancelRule" -> dialog?.dismissAllowingStateLoss()
            "acceptRule" -> dialog?.acceptRule(requireNotNull(call.argument<String>("rule")))
            "export" -> if (!picker) {
                val data = if (replacements) withContext(writes) {
                    appDb.exportReplacements(requireNotNull(call.argument<List<*>>("rows")))
                } else requireNotNull(call.argument<ByteArray>("data"))
                val name = when {
                    replacements -> "exportReplaceRule.json"
                    toc -> "exportTxtTocRule.json"
                    else -> "exportDictRule.json"
                }
                export.launch {
                    mode = HandleFileContract.EXPORT
                    fileData = HandleFileContract.FileData(name, data, "application/json")
                }
            }
            "ruleAction" -> when (call.argument<Int>("item")) {
                0 -> edit(null)
                1 -> document.launch {
                    mode = HandleFileContract.FILE
                    allowExtensions = arrayOf("txt", "json")
                }
                2 -> onlineImport(when {
                    replacements -> "replaceRuleRecordKey"
                    toc -> "tocRuleUrl"
                    else -> "dictRuleUrls"
                }, ::importRules).show(this)
                3 -> qr.launch()
                4 -> if (!replacements) withContext(IO) { (if (toc) DefaultRules.Toc else DefaultRules.Dictionary).install() }
                5 -> showHelp(when {
                    replacements -> "replaceRuleHelp"
                    toc -> "txtTocRuleHelp"
                    else -> "dictRuleHelp"
                })
                6 -> if (replacements) showDialogFragment<GroupManageDialog>()
            }
        }
        return null
    }
}
