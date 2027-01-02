/**
 * HitWidgetAbility.ets — 鸿蒙桌面万能卡片扩展能力（支持 2×2 下一节课/DDL 卡片 & 2×4 今日概览卡片）。
 */
import { Want } from '@kit.AbilityKit';
import { formBindingData, FormExtensionAbility, formInfo, formProvider } from '@kit.FormKit';
import { WidgetBridge } from '../widget/WidgetBridge';

export default class HitWidgetAbility extends FormExtensionAbility {
  onAddForm(want: Want): formBindingData.FormBindingData {
    const formId: string = String(want.parameters?.[formInfo.FormParam.IDENTITY_KEY] ?? '');
    if (formId.length > 0) {
      WidgetBridge.trackFormIdSync(this.context, formId, true);
    }
    const flat: Record<string, Object> = WidgetBridge.readFlatSnapshotSync(this.context);
    return formBindingData.createFormBindingData(flat);
  }

  onCastToNormalForm(formId: string): void {
    WidgetBridge.trackFormIdSync(this.context, formId, true);
  }

  onUpdateForm(formId: string): void {
    const flat: Record<string, Object> = WidgetBridge.readFlatSnapshotSync(this.context);
    const binding: formBindingData.FormBindingData = formBindingData.createFormBindingData(flat);
    formProvider.updateForm(formId, binding).catch(() => {});
  }

  onFormEvent(formId: string, _message: string): void {
    this.onUpdateForm(formId);
  }

  onRemoveForm(formId: string): void {
    WidgetBridge.trackFormIdSync(this.context, formId, false);
  }

  onAcquireFormState(_want: Want): formInfo.FormState {
    return formInfo.FormState.READY;
  }
}
