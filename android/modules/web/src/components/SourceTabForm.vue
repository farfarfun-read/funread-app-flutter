<template>
  <el-tabs id="source-edit">
    <el-tab-pane
      v-for="{ name, children } in Object.values(config)"
      :label="name"
      :key="name"
    >
      <el-form label-position="right" label-width="auto">
        <el-form-item
          v-for="{
            type,
            title,
            namespace,
            id,
            array,
            hint,
            required = false,
          } in children"
          :label="title"
          :key="title"
          :required="required"
        >
          <el-input
            v-if="type == 'String' && typeof namespace == 'undefined'"
            type="textarea"
            :model-value="getStringValue(id)"
            @update:model-value="(val: string) => setFieldValue(id, val)"
            :placeholder="hint"
            autosize
          />
          <el-input
            v-if="type == 'String' && typeof namespace != 'undefined'"
            type="textarea"
            :model-value="getNestedValue(namespace, id)"
            @update:model-value="(val: string) => setNestedValue(namespace, id, val)"
            :placeholder="hint"
            autosize
          />

          <el-switch
            v-if="(type as string) === 'Boolean'"
            :model-value="getBooleanValue(id)"
            @update:model-value="(val: string | number | boolean) => setFieldValue(id, Boolean(val))"
          />

          <el-input-number
            v-if="(type as string) === 'Number'"
            :model-value="getNumberValue(id)"
            @update:model-value="(val: number | undefined) => setFieldValue(id, val ?? 0)"
            :min="0"
          />

          <el-select
            v-if="(type as string) === 'Array'"
            :model-value="getNumberValue(id)"
            @update:model-value="(val: number) => setFieldValue(id, val)"
          >
            <el-option
              v-for="(optionName, index) in array"
              :value="index"
              :key="optionName"
              :label="optionName"
            />
          </el-select>
        </el-form-item>
      </el-form>
    </el-tab-pane>
  </el-tabs>
</template>

<script setup lang="ts">
import type { SourceConfig } from '@/config/sourceConfig'

const store = useSourceStore()
defineProps<{ config: SourceConfig }>()

const currentSource = computed(() => store.currentSource)

const getSourceRecord = () =>
  currentSource.value as unknown as Record<string, unknown>

const getStringValue = (id: string): string => {
  const val = getSourceRecord()[id]
  return typeof val === 'string' ? val : val == null ? '' : String(val)
}

const getBooleanValue = (id: string): boolean => {
  return Boolean(getSourceRecord()[id])
}

const getNumberValue = (id: string): number | undefined => {
  const val = getSourceRecord()[id]
  if (typeof val === 'number') return val
  if (typeof val === 'string' && val.trim() !== '') {
    const parsed = Number(val)
    return Number.isNaN(parsed) ? undefined : parsed
  }
  return undefined
}

const setFieldValue = (id: string, value: string | number | boolean) => {
  getSourceRecord()[id] = value
}

const getNestedValue = (namespace: string, id: string): string => {
  const sourceRecord = currentSource.value as unknown as Record<
    string,
    Record<string, string> | undefined
  >
  return sourceRecord[namespace]?.[id] ?? ''
}

const setNestedValue = (namespace: string, id: string, value: string) => {
  const sourceRecord = currentSource.value as unknown as Record<
    string,
    Record<string, string> | undefined
  >
  if (!sourceRecord[namespace] || typeof sourceRecord[namespace] !== 'object') {
    sourceRecord[namespace] = {}
  }
  sourceRecord[namespace]![id] = value
}
/* 
修改currentSource的属性 没有直接修改本身
const { currentSource } = storeToRefs(store);
 */
</script>

<style lang="scss" scoped>
:deep(.el-tab-pane) {
  height: calc(100vh - 105px);
  padding-top: 15px;
  padding-right: 5px;
  overflow-y: auto;
}
:deep(.el-tabs__header) {
  margin: 0;
}
</style>
