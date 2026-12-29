import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { wantAgent, WantAgent, common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN: number = 0x0000;
const TAG: string = 'AdGodKeepAlive';

/**
 * 长时任务（dataTransfer）封装：保护开启期间让系统允许 AdGod 在后台继续监听本地代理端口。
 * 启动失败不阻断代理本身（例如用户关闭了通知权限时仍可前台使用）。
 */
export class KeepAliveHelper {
  private active: boolean = false;

  isActive(): boolean {
    return this.active;
  }

  async start(context: common.UIAbilityContext): Promise<void> {
    if (this.active) {
      return;
    }
    try {
      const info: wantAgent.WantAgentInfo = {
        wants: [{
          bundleName: 'com.adgod.harmony',
          abilityName: 'EntryAbility'
        }],
        actionType: wantAgent.OperationType.START_ABILITY,
        requestCode: 0,
        wantAgentFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
      };
      const agent: WantAgent = await wantAgent.getWantAgent(info);
      await backgroundTaskManager.startBackgroundRunning(context, ['dataTransfer'], agent);
      this.active = true;
      hilog.info(DOMAIN, TAG, 'continuous task started (dataTransfer)');
    } catch (e) {
      this.active = false;
      hilog.warn(DOMAIN, TAG, 'start continuous task failed: %{public}s', JSON.stringify(e));
    }
  }

  async stop(context: common.UIAbilityContext): Promise<void> {
    if (!this.active) {
      return;
    }
    try {
      await backgroundTaskManager.stopBackgroundRunning(context);
      hilog.info(DOMAIN, TAG, 'continuous task stopped');
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'stop continuous task failed: %{public}s', JSON.stringify(e));
    }
    this.active = false;
  }
}

export const keepAliveHelper: KeepAliveHelper = new KeepAliveHelper();