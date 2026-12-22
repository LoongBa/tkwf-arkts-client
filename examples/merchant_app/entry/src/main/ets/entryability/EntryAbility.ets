import { AbilityConstant, UIAbility, Want } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { DemoHostStore } from '../common/DemoHostStore';

const DOMAIN: number = 0x0000;
const TAG: string = 'TkwfSample';

/**
 * Application entry. The SDK host is created here (UIAbility scope) and
 * disposed when the ability is destroyed; pages only subscribe/unsubscribe.
 */
export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, TAG, 'EntryAbility onCreate');
    DemoHostStore.init();
    DemoHostStore.bootstrap().catch((err: Object): void => {
      hilog.error(DOMAIN, TAG, 'Session bootstrap failed: %{public}s', JSON.stringify(err));
    });
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    windowStage.loadContent('pages/Index', (err: BusinessError) => {
      if (err.code !== 0) {
        hilog.error(DOMAIN, TAG, 'Failed to load Index: %{public}s', JSON.stringify(err));
      }
    });
  }

  onWindowStageDestroy(): void {
    hilog.info(DOMAIN, TAG, 'EntryAbility onWindowStageDestroy');
  }

  onDestroy(): void {
    hilog.info(DOMAIN, TAG, 'EntryAbility onDestroy');
    DemoHostStore.dispose().catch((err: Object): void => {
      hilog.error(DOMAIN, TAG, 'Host dispose failed: %{public}s', JSON.stringify(err));
    });
  }
}
