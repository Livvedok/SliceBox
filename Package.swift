// swift-tools-version: 5.9
import Foundation
import PackageDescription
let root=URL(fileURLWithPath:#filePath).deletingLastPathComponent().path
#if arch(arm64)
let architecture="arm64"
#else
let architecture="x86_64"
#endif
let package=Package(name:"SliceBox",platforms:[.macOS(.v14)],products:[.executable(name:"SliceBox",targets:["SliceBox"])],targets:[
 .systemLibrary(name:"PrintboxMesh",path:"Sources/MeshKernel"),
 .executableTarget(name:"SliceBox",dependencies:["PrintboxMesh"],path:"Sources/SliceBox",linkerSettings:[.unsafeFlags(["-L",root+"/.build/meshkernel-"+architecture,"-Xlinker","-rpath","-Xlinker",root+"/.build/meshkernel-"+architecture])])
])
