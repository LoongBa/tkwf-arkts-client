import {
  DomainClientError,
  PredicateNode,
  RpcEventData,
  SortNode,
  TkwfAuthState,
  TkwfAuthStateKind,
  TkwfCallOptions,
  TkwfCancelToken,
  TkwfErrorCodes,
  TkwfLoginAsOptions,
} from 'tkwf_sdk';
import {
  CreateStoreArgs,
  ListStoresArgs,
  StoreInfoDto,
  StoreRankingView,
  StoreRankingViewFields,
  StoreRankingViewQueryBuilder,
  StoreStatusEnum,
} from '../contract/Index';
import { DemoErrorInfo, describeDemoError } from '../common/DemoErrorPresenter';
import { DemoHostStore } from '../common/DemoHostStore';
import { DemoScenario, DemoScenarioState } from '../common/DemoHttpClient';

const PAGE_SIZE: number = 10;
const CALL_TIMEOUT_MS: number = 10000;

@Entry
@Component
struct Index {
  @State status: string = 'Booting…';
  @State userName: string = '';
  @State authenticated: boolean = false;
  @State stores: Array<StoreInfoDto> = [];
  @State ranking: Array<StoreRankingView> = [];
  @State totalCount: number = 0;
  @State storePage: number = 1;
  @State rankingHasNext: boolean = false;
  @State errorCode: string = '';
  @State errorMessage: string = '';
  @State traceId: string = '';
  @State retryAfter: number = 0;
  @State busy: boolean = false;
  @State searchText: string = '';
  @State newStoreName: string = '';
  @State newStoreAmount: string = '';
  @State eventLog: string = '';
  @State scenario: DemoScenario = DemoScenario.Normal;

  private unsubscribeAuth: (() => void) | null = null;
  private unsubscribeEvent: (() => void) | null = null;
  private activeCancel: TkwfCancelToken | null = null;
  private searchTimerId: number = -1;
  private rankingBuilder: StoreRankingViewQueryBuilder | null = null;

  aboutToAppear(): void {
    this.startup();
  }

  aboutToDisappear(): void {
    if (this.unsubscribeAuth !== null) {
      this.unsubscribeAuth();
      this.unsubscribeAuth = null;
    }
    if (this.unsubscribeEvent !== null) {
      this.unsubscribeEvent();
      this.unsubscribeEvent = null;
    }
    if (this.searchTimerId >= 0) {
      clearTimeout(this.searchTimerId);
      this.searchTimerId = -1;
    }
    if (this.activeCancel !== null) {
      this.activeCancel.cancel('page-disappear');
      this.activeCancel = null;
    }
    // The host is owned by EntryAbility, not by this page.
  }

  private async startup(): Promise<void> {
    this.begin('Restoring session…');
    try {
      DemoHostStore.init();
      const host = DemoHostStore.getHost();
      this.unsubscribeAuth = host.onAuthStateChanged((state: TkwfAuthState): void => {
        this.applyAuthState(state);
      });
      this.unsubscribeEvent = host.onEvent('StoreCreated', (event: RpcEventData): void => {
        this.eventLog = event.name + ' @ ' + event.timestamp;
      });
      await DemoHostStore.bootstrap();
      this.applyAuthState(host.authState);
      this.status = 'Ready';
      if (host.isAuthenticated) {
        await this.loadStores(true);
      }
    } catch (err) {
      this.showError(err as Object);
      this.status = 'Startup failed';
    } finally {
      this.busy = false;
    }
  }

  private applyAuthState(state: TkwfAuthState): void {
    if (state.kind === TkwfAuthStateKind.SessionKey) {
      this.authenticated = true;
      this.userName = state.userName === null ? 'demo user' : state.userName;
      return;
    }
    this.authenticated = false;
    this.userName = '';
    if (state.kind === TkwfAuthStateKind.Unauthenticated) {
      this.stores = [];
      this.ranking = [];
      this.totalCount = 0;
      this.storePage = 1;
      this.rankingBuilder = null;
    }
  }

  private begin(message: string): void {
    this.busy = true;
    this.status = message;
    this.errorCode = '';
    this.errorMessage = '';
    this.traceId = '';
    this.retryAfter = 0;
  }

  private showError(err: Object): void {
    const info: DemoErrorInfo = describeDemoError(err);
    this.errorCode = info.code;
    this.errorMessage = info.message;
    this.traceId = info.traceId;
    this.retryAfter = info.retryAfterSeconds === null ? 0 : info.retryAfterSeconds;
  }

  private async login(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.begin('Signing in…');
    try {
      const loginOptions = new TkwfLoginAsOptions();
      loginOptions.onProgress = (phase: string): void => {
        this.status = 'Secure login: ' + phase;
      };
      await DemoHostStore.getHost().guest.loginAs('demo', 'demo', loginOptions);
      this.status = 'Signed in';
      await this.loadStores(true);
    } catch (err) {
      this.showError(err as Object);
      this.status = 'Login failed';
    } finally {
      this.busy = false;
    }
  }

  private async logout(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.begin('Signing out…');
    try {
      await DemoHostStore.getHost().guest.logout();
      this.status = 'Signed out';
    } catch (err) {
      this.showError(err as Object);
      this.status = 'Logout failed';
    } finally {
      this.busy = false;
    }
  }

  private scheduleSearch(): void {
    if (this.searchTimerId >= 0) {
      clearTimeout(this.searchTimerId);
    }
    this.searchTimerId = setTimeout((): void => {
      this.searchTimerId = -1;
      this.reloadStores();
    }, 300);
  }

  private reloadStores(): void {
    this.loadStores(true);
  }

  private cancelActive(): void {
    const token = this.activeCancel;
    if (token !== null) {
      token.cancel('user-requested');
      this.activeCancel = null;
      this.status = 'Request cancelled';
    }
  }

  private async loadStores(reset: boolean): Promise<void> {
    const previous = this.activeCancel;
    if (previous !== null) {
      previous.cancel('superseded');
      this.activeCancel = null;
    }
    const token = new TkwfCancelToken();
    this.activeCancel = token;
    if (reset) {
      this.storePage = 1;
    }
    this.begin(reset ? 'Loading stores…' : 'Loading more stores…');
    try {
      const args: ListStoresArgs = {
        page: this.storePage,
        pageSize: PAGE_SIZE,
      };
      const keyword = this.searchText.trim();
      if (keyword.length > 0) {
        args.name = keyword;
      }
      const options: TkwfCallOptions = {
        cancelToken: token,
        timeoutMs: CALL_TIMEOUT_MS,
      };
      const response = await DemoHostStore.getApi().storeInfo.listStores(args, options);
      this.totalCount = response.totalCount;
      if (reset) {
        this.stores = response.nodes;
      } else {
        this.stores = this.stores.concat(response.nodes);
      }
      this.status = 'Loaded ' + this.stores.length.toString() + ' / ' +
        this.totalCount.toString() + ' store(s)';
    } catch (err) {
      if (!(err instanceof DomainClientError && err.code === TkwfErrorCodes.cancelled)) {
        this.showError(err as Object);
        this.status = 'Load failed';
      }
    } finally {
      if (this.activeCancel === token) {
        this.activeCancel = null;
      }
      this.busy = false;
    }
  }

  private async loadMore(): Promise<void> {
    if (this.busy || this.stores.length >= this.totalCount) {
      return;
    }
    this.storePage = this.storePage + 1;
    await this.loadStores(false);
  }

  private async loadRanking(reset: boolean): Promise<void> {
    if (this.busy) {
      return;
    }
    this.begin(reset ? 'Loading ranking…' : 'Loading ranking page 2…');
    try {
      let builder = this.rankingBuilder;
      if (reset || builder === null) {
        builder = DemoHostStore.getApi().storeRankingViewQuery();
        const keyword = this.searchText.trim();
        if (keyword.length > 0) {
          builder.where((fields: StoreRankingViewFields): PredicateNode<StoreRankingViewFields> =>
            fields.storeName.contains(keyword));
        }
        builder
          .orderBy((fields: StoreRankingViewFields): SortNode => fields.salesAmount.desc())
          .page(1, PAGE_SIZE);
        this.rankingBuilder = builder;
      } else {
        builder.nextPage(PAGE_SIZE);
      }
      if (builder === null) {
        return;
      }
      const options: TkwfCallOptions = { timeoutMs: CALL_TIMEOUT_MS };
      const page = await builder.toPage(options);
      this.ranking = page.items;
      this.rankingHasNext = page.pageInfo !== null ? page.pageInfo.hasNextPage : false;
      this.status = 'Ranking page ' + page.pageNumber.toString() + ' / ' +
        page.totalCount.toString() + ' row(s)';
    } catch (err) {
      this.showError(err as Object);
      this.status = 'Ranking failed';
    } finally {
      this.busy = false;
    }
  }

  private async createStore(): Promise<void> {
    if (this.busy) {
      return;
    }
    const name = this.newStoreName.trim();
    if (name.length === 0) {
      this.status = 'Enter a store name first';
      return;
    }
    this.begin('Creating store…');
    try {
      const args: CreateStoreArgs = {
        name: name,
        status: StoreStatusEnum.Active,
        tags: ['demo'],
      };
      // Known issue: the current ArkTS runtime encodes Decimal as a JSON
      // string, which HotChocolate rejects in variables. The mock accepts it;
      // keep the field empty when testing a real backend until the framework
      // Decimal scalar is fixed (see docs/Arkts).
      const amount = this.newStoreAmount.trim();
      if (amount.length > 0) {
        args.salesAmount = amount;
      }
      const options: TkwfCallOptions = {
        idempotencyKey: 'demo-create-' + Date.now().toString(),
        timeoutMs: CALL_TIMEOUT_MS,
      };
      const created = await DemoHostStore.getApi().storeInfo.createStore(args, options);
      this.stores = [created].concat(this.stores);
      this.totalCount = this.totalCount + 1;
      this.newStoreName = '';
      this.newStoreAmount = '';
      this.status = 'Created ' + created.name;
    } catch (err) {
      this.showError(err as Object);
      this.status = 'Create failed';
    } finally {
      this.busy = false;
    }
  }

  private setScenario(value: DemoScenario): void {
    DemoScenarioState.current = value;
    this.scenario = value;
    this.status = 'Scenario: ' + value.toString();
  }

  build() {
    Column({ space: 10 }) {
      Text('TKWF ArkTS Demo')
        .fontSize(22)
        .fontWeight(FontWeight.Bold)
      Text('Status: ' + this.status)
        .fontSize(13)
      Text(this.authenticated ? 'Signed in as ' + this.userName : 'Not signed in')
        .fontSize(13)
        .fontColor(this.authenticated ? '#2e7d32' : '#b26a00')

      if (!this.authenticated) {
        Column({ space: 8 }) {
          Text('This sample runs against a built-in mock HTTP client by default. ' +
            'Edit DemoConfig.useMockTransport/endpoint to test a real TKWF WebApi.')
            .fontSize(12)
            .fontColor('#555555')
          Button('Sign in (demo/demo)')
            .width('100%')
            .enabled(!this.busy)
            .onClick((): void => {
              this.login();
            })
        }
        .padding(12)
        .borderRadius(8)
        .backgroundColor('#f3f4f6')
        .width('100%')
      } else {
        Row({ space: 8 }) {
          Button('Sign out')
            .enabled(!this.busy)
            .onClick((): void => {
              this.logout();
            })
          Button('Cancel request')
            .enabled(this.busy)
            .onClick((): void => {
              this.cancelActive();
            })
        }

        Row({ space: 8 }) {
          TextInput({ placeholder: 'Search store name', text: this.searchText })
            .layoutWeight(1)
            .onChange((value: string): void => {
              this.searchText = value;
              this.scheduleSearch();
            })
          Button('Search')
            .enabled(!this.busy)
            .onClick((): void => {
              this.reloadStores();
            })
        }

        Row({ space: 8 }) {
          Button('Load more')
            .enabled(!this.busy && this.stores.length < this.totalCount)
            .onClick((): void => {
              this.loadMore();
            })
          Button('Ranking')
            .enabled(!this.busy)
            .onClick((): void => {
              this.loadRanking(true);
            })
          Button('Next ranking page')
            .enabled(!this.busy && this.rankingHasNext)
            .onClick((): void => {
              this.loadRanking(false);
            })
        }

        Row({ space: 8 }) {
          TextInput({ placeholder: 'New store name', text: this.newStoreName })
            .layoutWeight(1)
            .onChange((value: string): void => {
              this.newStoreName = value;
            })
          TextInput({ placeholder: 'Amount (optional)', text: this.newStoreAmount })
            .layoutWeight(1)
            .onChange((value: string): void => {
              this.newStoreAmount = value;
            })
          Button('Create')
            .enabled(!this.busy)
            .onClick((): void => {
              this.createStore();
            })
        }

        Text('Mock scenario: ' + this.scenario.toString())
          .fontSize(12)
        Row({ space: 6 }) {
          Button('401').fontSize(12).onClick((): void => {
            this.setScenario(DemoScenario.Unauthorized);
          })
          Button('429').fontSize(12).onClick((): void => {
            this.setScenario(DemoScenario.RateLimited);
          })
          Button('Validation').fontSize(12).onClick((): void => {
            this.setScenario(DemoScenario.Validation);
          })
          Button('500').fontSize(12).onClick((): void => {
            this.setScenario(DemoScenario.ServerError);
          })
          Button('Reset').fontSize(12).onClick((): void => {
            this.setScenario(DemoScenario.Normal);
          })
        }

        if (this.eventLog.length > 0) {
          Text('Event: ' + this.eventLog)
            .fontSize(12)
            .fontColor('#6a1b9a')
        }
      }

      if (this.errorCode.length > 0) {
        Column({ space: 4 }) {
          Text('Error ' + this.errorCode)
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor('#c62828')
          Text(this.errorMessage)
            .fontSize(12)
            .fontColor('#c62828')
          if (this.traceId.length > 0) {
            Text('traceId: ' + this.traceId)
              .fontSize(11)
              .fontColor('#888888')
          }
          if (this.retryAfter > 0) {
            Text('Retry after ' + this.retryAfter.toFixed(0) + 's')
              .fontSize(12)
              .fontColor('#c62828')
          }
        }
        .padding(10)
        .borderRadius(8)
        .backgroundColor('#fff1f0')
        .width('100%')
      }

      List({ space: 6 }) {
        ListItem() {
          Text('Stores (' + this.stores.length.toString() + '/' +
            this.totalCount.toString() + ')')
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
        }
        ForEach(this.stores, (item: StoreInfoDto) => {
          ListItem() {
            Column({ space: 2 }) {
              Text(item.name)
                .fontSize(14)
              Text('id ' + item.id.toString() + ' · ' + item.salesAmount + ' · ' +
                (item.status === StoreStatusEnum.Active ? 'Active' : 'Closed'))
                .fontSize(12)
                .fontColor('#666666')
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%')
          }
        }, (item: StoreInfoDto): string => item.id.toString())
        if (this.stores.length === 0) {
          ListItem() {
            Text('No stores yet. Sign in and press Search.')
              .fontSize(13)
              .fontColor('#888888')
          }
        }
        ListItem() {
          Text('Ranking')
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
        }
        ForEach(this.ranking, (item: StoreRankingView) => {
          ListItem() {
            Text(item.storeName + ' · ' + item.salesAmount + ' · orders ' +
              item.orderCount.toString())
              .fontSize(13)
          }
        }, (item: StoreRankingView): string => 'ranking-' + item.id.toString())
        if (this.ranking.length === 0) {
          ListItem() {
            Text('No ranking rows yet. Press Ranking.')
              .fontSize(13)
              .fontColor('#888888')
          }
        }
      }
      .layoutWeight(1)
      .width('100%')
    }
    .padding(16)
    .width('100%')
    .height('100%')
  }
}
