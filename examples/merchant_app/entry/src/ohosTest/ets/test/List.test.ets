// Instrument-test entry. Every `*.test.ets` suite must be imported and
// invoked here so DevEco / hvigor discovers it.

import crossSdkFixtureTest from './CrossSdkFixture.test';
import demoHttpClientTest from './DemoHttpClient.test';
import generatedContractTest from './GeneratedContract.test';
import hostAndSessionTest from './HostAndSession.test';
import queryBuilderEnumTest from './QueryBuilderEnum.test';
import restTransportTest from './RestTransport.test';
import scalarBoundaryTest from './ScalarBoundary.test';

export default function testsuite(): void {
  crossSdkFixtureTest();
  scalarBoundaryTest();
  queryBuilderEnumTest();
  restTransportTest();
  hostAndSessionTest();
  generatedContractTest();
  demoHttpClientTest();
}
