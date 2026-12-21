// Local unit test entry (`hvigorw test`, Previewer runtime on the desktop).
// The suites live under `src/ohosTest/ets/test` so the same files also build as
// the instrumented ohosTest HAP (`hvigorw assembleHap -p module=entry@ohosTest`)
// and run on a device/emulator via `onDeviceTest`.

import crossSdkFixtureTest from '../ohosTest/ets/test/CrossSdkFixture.test';
import generatedContractTest from '../ohosTest/ets/test/GeneratedContract.test';
import hostAndSessionTest from '../ohosTest/ets/test/HostAndSession.test';
import scalarBoundaryTest from '../ohosTest/ets/test/ScalarBoundary.test';

export default function testsuite(): void {
  crossSdkFixtureTest();
  scalarBoundaryTest();
  hostAndSessionTest();
  generatedContractTest();
}
