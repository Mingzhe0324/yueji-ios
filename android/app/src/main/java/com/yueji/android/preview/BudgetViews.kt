package com.yueji.android.preview

import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import java.time.YearMonth

@Composable fun BudgetEditor(data: Ledger, busy: Boolean, close: () -> Unit,
    save: (YearMonth, Long, Long?, Map<String, Long>) -> Unit) {
    var month by remember { mutableStateOf(YearMonth.now()) }
    var default by remember { mutableStateOf(amount(data.budget)) }
    var custom by remember(month) { mutableStateOf(data.monthBudgets.containsKey(month.toString())) }
    var override by remember(month) { mutableStateOf(amount(data.monthBudgets[month.toString()] ?: data.budget)) }
    var limits by remember(month) { mutableStateOf(data.categoryBudgets[month.toString()].orEmpty().mapValues { amount(it.value) }) }
    var category by remember { mutableStateOf("") }
    var error by remember { mutableStateOf<String?>(null) }
    val monthDirty = custom != data.monthBudgets.containsKey(month.toString()) ||
        override != amount(data.monthBudgets[month.toString()] ?: data.budget) ||
        limits != data.categoryBudgets[month.toString()].orEmpty().mapValues { amount(it.value) }
    EditPage("预算", busy, close, {
        try { save(month, parseMoney(default, true), if (custom) parseMoney(override, true) else null,
            limits.mapValues { parseMoney(it.value, true) }.filterValues { it > 0 }) }
        catch (e: Exception) { error = e.message }
    }) {
        Field("默认每月预算（RM）", default) { default = it }
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
            TextButton(enabled = month > YearMonth.of(2000, 1), onClick = { if (monthDirty) error = "请先保存本月修改，再切换月份" else month = month.minusMonths(1) }) { Text("上月") }
            Text(month.toString())
            TextButton(enabled = month < YearMonth.of(2100, 12), onClick = { if (monthDirty) error = "请先保存本月修改，再切换月份" else month = month.plusMonths(1) }) { Text("下月") }
        }
        Text("切换月份前请先保存本月修改。", style = MaterialTheme.typography.bodySmall)
        Toggle("这个月单独设置", custom) { custom = it }
        if (custom) Field("本月基础预算（RM）", override) { override = it }
        Text("分类限额", style = MaterialTheme.typography.titleMedium)
        limits.forEach { (name, value) ->
            Field("$name（RM）", value) { limits = limits + (name to it) }
            TextButton(onClick = { limits = limits - name }) { Text("移除 $name 限额") }
        }
        val categories = (listOf("餐饮", "交通", "购物", "账单", "娱乐", "其他") + data.entries.map { it.category } + data.entries.flatMap { it.items.map { item -> item.category } }).distinct().filter { it !in limits }
        Choice("添加分类", category, categories.map { it to it }) { category = it; limits = limits + (it to ""); category = "" }
        Text("分类限额只用于本月，不会增加总预算。已分配收入另加到对应月份；不计预算的消费不占限额。", style = MaterialTheme.typography.bodySmall)
        error?.let { Text(it, color = MaterialTheme.colorScheme.error) }
    }
}
