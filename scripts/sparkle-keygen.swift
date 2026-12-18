#!/usr/bin/env swift
// 生成 Sparkle 2 用的 EdDSA（ed25519）更新签名密钥对（票 #82）。
//
// 用法：
//   swift scripts/sparkle-keygen.swift --out ~/.config/museloop/sparkle/EdDSA.key
//
// 输出：
//   - 私钥文件：64 字节 raw（seed||public）的 base64，与 Sparkle 的
//     sign_update / generate_appcast --ed-key-file 认的格式一致；
//   - 公钥：32 字节 base64，写进 App 的 Info.plist 的 SUPublicEDKey。
//
// 私钥写在仓库外（不进 git），仓库里只留公钥。
import Foundation
import CryptoKit

var outputPath = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent(".config/museloop/sparkle/EdDSA.key")

var index = 1
let arguments = CommandLine.arguments
while index < arguments.count {
    switch arguments[index] {
    case "--out":
        index += 1
        guard index < arguments.count else {
            FileHandle.standardError.write(Data("--out 后面要跟路径\n".utf8))
            exit(2)
        }
        outputPath = URL(fileURLWithPath: arguments[index])
    default:
        FileHandle.standardError.write(Data("未知参数：\(arguments[index])\n".utf8))
        exit(2)
    }
    index += 1
}

if FileManager.default.fileExists(atPath: outputPath.path) {
    FileHandle.standardError.write(Data("私钥文件已存在，不覆盖：\(outputPath.path)\n".utf8))
    exit(1)
}

let privateKey = Curve25519.Signing.PrivateKey()
let rawPrivate = privateKey.rawRepresentation            // 64 字节：seed || public
let rawPublic = privateKey.publicKey.rawRepresentation    // 32 字节

let directory = outputPath.deletingLastPathComponent()
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
try Data((rawPrivate.base64EncodedString() + "\n").utf8).write(to: outputPath)
try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: outputPath.path)

print("私钥：\(outputPath.path)（权限 600，不进仓库）")
print("公钥（写进 Info.plist 的 SUPublicEDKey）：")
print(rawPublic.base64EncodedString())
