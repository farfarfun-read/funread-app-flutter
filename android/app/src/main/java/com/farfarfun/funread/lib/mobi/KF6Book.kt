package com.farfarfun.funread.lib.mobi

import com.farfarfun.funread.lib.mobi.entities.KF6Section
import com.farfarfun.funread.lib.mobi.entities.MobiEntryHeaders
import com.farfarfun.funread.lib.mobi.entities.NCX
import com.farfarfun.funread.lib.mobi.entities.TOC


/**
 * Kindle Format 6 Book
 */
class KF6Book(
    pdbFile: PDBFile,
    headers: MobiEntryHeaders,
    kf8BoundaryOffset: Int,
    resourceStart: Int
) : MobiBook(pdbFile, headers, kf8BoundaryOffset, resourceStart) {

    lateinit var sections: List<KF6Section>
    lateinit var sectionIdMap: LinkedHashMap<Int, ArrayList<TOC>>

    init {
        sections = recordSections()
        processNCX()
        processSectionsMap()
    }

    fun getResourceByHref(href: String): ByteArray? {
        val recindex = href.substringAfter("recindex:").toIntOrNull() ?: return null
        return getResource(recindex - 1).array()
    }

    fun getSectionText(section: KF6Section): String {
        return String(readTextBytes(section.start, section.length), charset)
    }

    fun getSectionByHref(href: String): KF6Section? {
        val index = getIndexByHref(href)
        return sections.getOrNull(index)
    }

    private fun processSectionsMap() {
        sectionIdMap = linkedMapOf()
        if (toc == null) {
            return
        }
        fun fmap(item: TOC) {
            val index = getIndexByHref(item.href)
            if (index == -1) return
            val array = sectionIdMap.getOrPut(index) { arrayListOf() }
            array.add(item)
            item.subitems?.forEach(::fmap)
        }
        toc!!.forEach(::fmap)
    }

    private fun getIndexByHref(href: String): Int {
        val filepos = href.substringAfter("filepos:").toIntOrNull() ?: return -1
        return sections.indexOfFirst { it.end > filepos }
    }

    private fun processNCX() {
        val ncx = getNCX() ?: return
        fun fmap(item: NCX): TOC {
            val filepos = item.offset!!
            val href = "filepos:${filepos.toString().padStart(10, '0')}"
            return TOC(item.label, href, item.children?.map(::fmap))
        }
        toc = ncx.map(::fmap)
    }

    companion object {
        val mbpPagebreakRegex = "(?i)<\\s*(?:mbp:)?pagebreak[^>]*>".toRegex()
    }

}
