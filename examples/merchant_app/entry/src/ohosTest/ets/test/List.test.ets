// Instrument-test entry. Every `*.test.ets` suite must be imported and
// invoked here so DevEco / hvigor discovers it.

import crossSdkFixtureTest from './CrossSdkFixture.test';
import generatedContractTest from './GeneratedContract.test';
import hostAndSessionTest from './HostAndSession.test';
import scalarBoundaryTest from './ScalarBoundary.test';

export default function testsuite(): void {
  crossSdkFixtureTest();
  scalarBoundaryTest();
  hostAndSessionTest();
  generatedContractTest();
}
