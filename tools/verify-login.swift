import Foundation
import Security
enum IEEEStore { static let dashboard = URL(string:"https://ieee.submission.researchexchange.com/submission/dashboard?userRole=all")! }
@main struct VerifyLogin {
    @MainActor static func main() {
        precondition(Portal.ieee.passwordPage(URL(string:"https://services10.ieee.org/idp/SSO.saml2")!))
        for address in ["http://services10.ieee.org/idp/SSO.saml2","https://example.org/idp/SSO.saml2",
                        "https://services10.ieee.org.example.com/idp/SSO.saml2","https://services10.ieee.org:444/idp/SSO.saml2",
                        "https://user@services10.ieee.org/idp/SSO.saml2","https://services10.ieee.org/another",
                        "https://ieee.submission.researchexchange.com/idp/SSO.saml2"] {
            precondition(!Portal.ieee.passwordPage(URL(string:address)!))
        }
        precondition(Portal.openReview.passwordPage(URL(string:"https://openreview.net/login")!))
        precondition(Portal.openReview.storeID != Portal.ieee.storeID)
        for address in ["http://openreview.net/login","https://openreview.net:444/login","https://openreview.net.fake.org/login","https://openreview.net/forum","https://user@openreview.net/login","https://services10.ieee.org/idp/SSO.saml2"] {
            precondition(!Portal.openReview.passwordPage(URL(string:address)!))
        }
        let stamp=Date(timeIntervalSince1970:0)
        precondition(PortalLogin.retryDate("120",now:stamp)==stamp.addingTimeInterval(120))
        precondition(PortalLogin.retryDate("Thu, 01 Jan 1970 00:01:00 GMT",now:stamp)==stamp.addingTimeInterval(60))
        precondition(PortalLogin.retryDate(nil,now:stamp)==nil)
        precondition(PortalLogin.retryDate("invalid",now:stamp)==nil)
        let suite = "PaperDeckTest." + UUID().uuidString
        let defaults = UserDefaults(suiteName:suite)!
        defer { defaults.removePersistentDomain(forName:suite) }
        var now = stamp
        defaults.set(stamp.addingTimeInterval(12), forKey:"OpenReview.loginLimit")
        defaults.set(true,forKey:"openReviewAutoLoginPaused")
        defaults.set(true,forKey:"openReviewLocalAutoLogin")
        let review = PortalLogin(.openReview,defaults:defaults,clock:{ now })
        let ieee = PortalLogin(.ieee,defaults:defaults,clock:{ now })
        precondition(review.limited && !review.paused && review.enabled && !review.canStartRequest())
        precondition(!ieee.limited && ieee.canStartRequest())
        now = stamp.addingTimeInterval(12)
        precondition(review.canStartRequest() && !review.limited && !review.paused)
        precondition(defaults.object(forKey:"OpenReview.loginLimit")==nil)
        ieee.limit("120")
        precondition(!ieee.canStartRequest() && !ieee.limitMessage.contains("首选项"))
        now.addTimeInterval(30)
        ieee.limit("10")
        precondition(ieee.until==stamp.addingTimeInterval(132))
        now.addTimeInterval(90)
        precondition(ieee.canStartRequest())
        review.limit()
        precondition(!review.canStartRequest() && review.limitMessage.contains("建议") && !ieee.limited)
        now.addTimeInterval(299)
        precondition(!review.canStartRequest())
        now.addTimeInterval(1)
        precondition(review.canStartRequest() && review.enabled)
        review.pause()
        review.limit("8")
        now.addTimeInterval(9)
        precondition(review.canStartRequest() && review.paused)
        ieee.disable()
        ieee.limit("3")
        now.addTimeInterval(4)
        precondition(ieee.canStartRequest() && !ieee.enabled)
        defaults.set(true,forKey:"ieeeAutoLoginPaused")
        defaults.set(stamp,forKey:"IEEE.loginLimit")
        let old = PortalLogin(.ieee,defaults:defaults,clock:{ now })
        precondition(!old.limited && !old.paused)
        let fresh = PortalLogin(.ieee,defaults:defaults,clock:{now})
        fresh.apply(AccountSecret(account:"test",password:"fixture"),automatic:true)
        defaults.set(true,forKey:"ieeeAutoLoginPaused")
        fresh.retryLegacyIEEE()
        precondition(fresh.canSignIn)
        fresh.pause()
        fresh.retryLegacyIEEE()
        precondition(!fresh.canSignIn && fresh.paused)
        fresh.signedIn()
        precondition(fresh.canSignIn)
        print("Independent timeouts, old markers, fallback, disabled and verification states passed.")
        do {
            let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at:dir) }
            let url=dir.appendingPathComponent("fixture")
            let example=UUID().uuidString
            let a=AccountSecret(account:"fixture-A",password:"local-only 🐈")
            let b=AccountSecret(account:"fixture-B",password:"password-test-2")
            let accounts=AccountVault.Accounts(review:a,ieee:b)
            for value in ["","123"," 123 ","    "] {
                precondition(!AccountVault.acceptsNewPassword(value))
                precondition((try? AccountVault.create(value,at:url)) == nil)
            }
            precondition(AccountVault.acceptsNewPassword("四字密码"))
            let shortURL=dir.appendingPathComponent("minimum")
            _ = try AccountVault.create("4926",at:shortURL).saving(accounts)
            let restored=try AccountVault.unlock("4926",at:shortURL).1
            precondition(restored==accounts)
            print("PASS App password boundary, four-character save and unlock")
            let original=try AccountVault.create(example,at:url).saving(accounts)
            let namesURL=url.appendingPathExtension("names")
            let attrs=try FileManager.default.attributesOfItem(atPath:namesURL.path)
            precondition((attrs[.posixPermissions] as? NSNumber)?.intValue==0o600)
            let cache=try Data(contentsOf:namesURL)
            precondition(cache.range(of:Data(a.password.utf8))==nil && cache.range(of:Data(b.password.utf8))==nil)
            let names=MacAutoLogin.displayNames(at:url)
            precondition(names?.ieee==b.account && names?.review==a.account && names?.springer==nil)
            try FileManager.default.removeItem(at:namesURL)
            precondition(AccountVault.Names.read(at:url)==nil)
            _=try AccountVault.unlock(example,at:url)
            precondition(AccountVault.Names.read(at:url)?.review==a.account)
            let bytes=try Data(contentsOf:url)
            for text in [example,a.account,a.password,b.account,b.password] {
                precondition(bytes.range(of:Data(text.utf8))==nil)
            }
            let info=try FileManager.default.attributesOfItem(atPath:url.path)
            precondition((info[.posixPermissions] as? NSNumber)?.intValue==0o600)
            precondition((try? AccountVault.unlock(example+"x",at:url))==nil)
            let (unlocked,first)=try AccountVault.unlock(example,at:url)
            precondition(first==accounts)
            let changed=AccountVault.Accounts(review:a,ieee:nil)
            let next=try unlocked.saving(changed)
            precondition(AccountVault.Names.read(at:url)?.ieee==nil)
            try cache.write(to:namesURL)
            precondition(AccountVault.Names.read(at:url)==nil)
            precondition((try? original.saving(accounts))==nil)
            let second=try AccountVault.unlock(example,at:url).1
            precondition(second==changed)
            let rotated=try AccountVault.create(example+"!",at:url,replacing:next).saving(accounts)
            precondition((try? AccountVault.unlock(example,at:url))==nil)
            let after=try AccountVault.unlock(example+"!",at:url).1
            precondition(after==accounts)
            try rotated.remove()
            precondition(!FileManager.default.fileExists(atPath:namesURL.path))
            print("PASS names-only owner-readable cache, migration, stale revision and deletion")
            precondition(!FileManager.default.fileExists(atPath:url.path))
            review.apply(a,automatic:true)
            ieee.apply(b,automatic:true)
            review.finish();ieee.finish()
            precondition((try? review.credential())==a && (try? ieee.credential())==b)
            review.limit("12")
            precondition((try? review.credential())==nil)
            now=now.addingTimeInterval(14)
            precondition((try? review.credential())==a)
            review.pause()
            precondition((try? review.credential())==nil)
            ieee.apply(nil,automatic:false)
            precondition((try? ieee.credential())==nil && ieee.sessionAccount==nil)
            print("Encrypted storage, restart, wrong password, rotation, deletion and session filters passed.")
        } catch { fatalError("Fixture vault operation failed: "+error.localizedDescription) }
        print("Verified both portal origins and independent session stores.")
    }
}
