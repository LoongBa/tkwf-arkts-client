import {
  AssetSessionStorage,
  DomainClientError,
  TkwfAuthState,
  TkwfAuthStateKind,
  TkwfHost,
  TkwfOptions,
} from 'tkwf_sdk';
import {
  CreateStoreArgs,
  ListStoresArgs,
  MerchantApi,
  StoreRankingViewFields,
} from '../contract/Index';

function describeError(err: Object): string {
  if (err instanceof DomainClientError) {
    return err.code + ': ' + err.message;
  }
  if (err instanceof Error) {
    return err.message;
  }
  return String(err);
}

@Entry
@Component
struct Index {
  @State status: string = 'Booting…';
  @State userName: string = '';
  @State stores: Array<string> = [];
  @State ranking: Array<string> = [];
  @State errorText: string = '';
  @State busy: boolean = false;

  private host: TkwfHost | null = null;
  private api: MerchantApi | null = null;
  private unsubscribeAuth: (() => void) | null = null;

  aboutToAppear(): void {
    this.start();
  }

  aboutToDisappear(): void {
    const unsubscribe = this.unsubscribeAuth;
    this.unsubscribeAuth = null;
    if (unsubscribe !== null) {
      unsubscribe();
    }
    const host = this.host;
    this.host = null;
    this.api = null;
    if (host !== null) {
      host.dispose().catch((err: Object): void => {
        console.error('TkwfHost dispose failed: ' + describeError(err));
      });
    }
  }

  private async start(): Promise<void> {
    this.busy = true;
    this.errorText = '';
    try {
      // ── Host creation (no IO in constructor) ──
      // Replace with the real gateway endpoint. Session blob goes to Asset
      // Store Kit; for demo simplicity plaintext login is enabled here.
      const options = new TkwfOptions('https://example.test/graphql');
      options.useSecureLogin = false;
      options.storage = new AssetSessionStorage('tkwf.sample.');
      const host = new TkwfHost('session', options);
      this.host = host;

      // Generated API aggregate: credentials/tenant resolve per call, so the
      // api object stays valid across login/logout.
      const api = MerchantApi.fromHost(host);
      this.api = api;

      this.unsubscribeAuth = host.onAuthStateChanged((state: TkwfAuthState): void => {
        if (state.kind === TkwfAuthStateKind.SessionKey) {
          this.userName = state.userName === null ? '(unknown)' : state.userName;
        } else {
          this.userName = '';
        }
      });

      await host.bootstrap();
      this.status = 'Ready';
    } catch (err) {
      this.errorText = describeError(err as Object);
      this.status = 'Bootstrap failed';
    } finally {
      this.busy = false;
    }
  }

  private async login(): Promise<void> {
    const host = this.host;
    if (host === null) {
      return;
    }
    this.busy = true;
    this.errorText = '';
    try {
      // Demo only: useSecureLogin=false above. Production defaults to secure
      // login (challenge + PBKDF2 + HMAC) via host.guest.loginAs().
      await host.guest.loginAs('admin', 'demo-password');
      this.status = 'Logged in';
    } catch (err) {
      this.errorText = describeError(err as Object);
    } finally {
      this.busy = false;
    }
  }

  private async logout(): Promise<void> {
    const host = this.host;
    if (host === null) {
      return;
    }
    this.busy = true;
    this.errorText = '';
    try {
      await host.guest.logout();
      this.stores = [];
      this.ranking = [];
      this.status = 'Logged out';
    } catch (err) {
      this.errorText = describeError(err as Object);
    } finally {
      this.busy = false;
    }
  }

  private async loadStores(): Promise<void> {
    const api = this.api;
    if (api === null) {
      return;
    }
    this.busy = true;
    this.errorText = '';
    try {
      const args: ListStoresArgs = { page: 1, pageSize: 20 };
      const response = await api.storeInfo.listStores(args);
      const rows: Array<string> = [];
      for (const node of response.nodes) {
        rows.push(node.name + ' · ' + node.salesAmount + ' · ' + node.bizDate);
      }
      this.stores = rows;
      this.status = 'Loaded ' + response.totalCount.toString() + ' store(s)';
    } catch (err) {
      this.errorText = describeError(err as Object);
    } finally {
      this.busy = false;
    }
  }

  private async loadRankingPage(): Promise<void> {
    const api = this.api;
    if (api === null) {
      return;
    }
    this.busy = true;
    this.errorText = '';
    try {
      const query = api.storeRankingViewQuery();
      query
        .where((fields: StoreRankingViewFields) => fields.salesAmount.gte('1000.00'))
        .orderBy((fields: StoreRankingViewFields) => fields.salesAmount.desc())
        .page(1, 10);
      const page = await query.toPage();
      const rows: Array<string> = [];
      for (const item of page.items) {
        rows.push(item.storeName + ' · ' + item.salesAmount);
      }
      this.ranking = rows;
      this.status = 'Ranking page ' + page.pageNumber.toString() +
        ' / ' + page.totalCount.toString() + ' row(s)';
    } catch (err) {
      this.errorText = describeError(err as Object);
    } finally {
      this.busy = false;
    }
  }

  private async createSampleStore(): Promise<void> {
    const api = this.api;
    if (api === null) {
      return;
    }
    this.busy = true;
    this.errorText = '';
    try {
      const args: CreateStoreArgs = {
        name: 'Demo Store',
        salesAmount: '12345.67',
        openedAt: '2026-01-01T00:00:00.000Z',
        bizDate: '2026-01-01',
        tags: ['sample'],
      };
      const created = await api.storeInfo.createStore(args);
      this.status = 'Created store ' + created.id.toString();
    } catch (err) {
      this.errorText = describeError(err as Object);
    } finally {
      this.busy = false;
    }
  }

  build() {
    Column({ space: 12 }) {
      Text('TKWF ArkTS Sample')
        .fontSize(22)
        .fontWeight(FontWeight.Bold)
      Text('Status: ' + this.status)
        .fontSize(14)
      Text(this.userName.length > 0 ? 'User: ' + this.userName : 'Not logged in')
        .fontSize(14)

      Row({ space: 8 }) {
        Button('Login')
          .enabled(!this.busy)
          .onClick((): void => {
            this.login();
          })
        Button('Logout')
          .enabled(!this.busy)
          .onClick((): void => {
            this.logout();
          })
      }

      Row({ space: 8 }) {
        Button('Load stores')
          .enabled(!this.busy)
          .onClick((): void => {
            this.loadStores();
          })
        Button('Ranking page')
          .enabled(!this.busy)
          .onClick((): void => {
            this.loadRankingPage();
          })
        Button('Create sample')
          .enabled(!this.busy)
          .onClick((): void => {
            this.createSampleStore();
          })
      }

      if (this.errorText.length > 0) {
        Text(this.errorText)
          .fontSize(13)
          .fontColor('#c62828')
      }

      List({ space: 6 }) {
        ForEach(this.stores, (row: string, index: number) => {
          ListItem() {
            Text(row).fontSize(14)
          }
        }, (row: string, index: number) => index.toString() + ':' + row)
        ForEach(this.ranking, (row: string, index: number) => {
          ListItem() {
            Text(row).fontSize(14)
          }
        }, (row: string, index: number) => index.toString() + ':' + row)
      }
        .layoutWeight(1)
        .width('100%')
    }
      .padding(24)
      .width('100%')
      .height('100%')
  }
}
