#if PAPERDECK_TEST_FIXTURE
import Foundation
import UIKit

@MainActor enum AccountFlow {
    static func wait(_ store:Credentials) async throws {
        for _ in 0..<200 {
            if !store.busy {return}
            try await Task.sleep(nanoseconds:50_000_000)
        }
        throw SubmissionReadError("Timed out waiting for account operation")
    }
    static func run(_ phase:String) async throws {
        precondition(Bundle.main.bundleIdentifier=="app.paperdeck.test.fixture")
        let store=Credentials()
        let sites=Portal.managed
        let profiles=sites.enumerated().map { index,portal -> AccountVault.Extra in
            let name="secondary-\(index)@example.invalid"
            let uuid=UUID(uuidString:"C1B5C93E-8AFB-43A6-B8BC-12345678900\(index)")!
            let profile=AccountVault.Profile(id:uuid,portal:portal,name:name,alias:"Fixture \(index)",enabled:true)
            precondition(AccountVault.Profile.identifier(profile.key)==uuid)
            return .init(profile:profile,secret:.init(account:name,password:"synthetic-extra"))
        }
        let dummy=AccountVault.Accounts(
            review:AccountSecret(account:"demo-a@example.invalid",password:"synthetic-a"),
            ieee:AccountSecret(account:"demo-b@example.invalid",password:"synthetic-b"),
            springer:.init(account:"demo-c@example.invalid",password:"synthetic-c"),
            taylor:.init(account:"tf@example.invalid",password:"synthetic-tf"),
            wiley:.init(account:"wi@example.invalid",password:"synthetic-wi"),extras:profiles,trackers:[UUID(uuidString:"F18D9711-45E1-4C67-92A9-45245DABBD12")!])
        let pin="fixture-only"
        if phase=="--account-seed" {
            try DeviceLogin.remove()
            var saved=false
            store.save(dummy,remember:true,pass:pin,face:false,settings:RefreshSettings(),deviceLogin:true){saved=true}
            try await wait(store)
            guard saved,DeviceLogin.read()==dummy else {
                print("FAIL synthetic seed",store.status)
                throw SubmissionReadError("Could not seed test login")
            }
            print("PASS synthetic account seed")
            return
        }
        defer {try? DeviceLogin.remove()}
        let restart=await store.refreshAccounts()
        guard store.locked,store.list.empty,restart==dummy else {throw SubmissionReadError("Failed cold start")}
        print("PASS locked editor with ten accounts across five providers after process restart")
        var optOut=restart
        let disabled=profiles.map{ item in
            var profile=item.profile
            profile.enabled=false
            return AccountVault.Extra(profile:profile,secret:item.secret)
        }
        optOut.extras=disabled
        guard optOut.forRefresh(true,true,true).extras?.isEmpty==true else {throw SubmissionReadError("Disabled account scheduled")}
        let defaults=UserDefaults.standard
        func ensure(_ condition:Bool,_ reason:String) throws {
            if !condition {throw SubmissionReadError(reason)}
        }
        var opened=false
        store.unlock("wrong-fixture-pin"){opened=true}
        try await wait(store)
        try ensure(!opened && store.locked && store.list.empty,"Wrong password opened editor")
        store.unlock(pin){opened=true}
        store.lock()
        try await wait(store)
        try ensure(!opened && store.locked && store.list.empty,"Late unlock after lock")
        print("PASS wrong password and interrupted unlock leave editor locked")
        store.unlock(pin){opened=true}
        try await wait(store)
        try ensure(opened && store.list==dummy,"Correct pass did not restore editor")
        let original=try Data(contentsOf:AccountVault.location)
        var completed=false
        store.save(dummy,remember:true,pass:"abc",face:false,settings:RefreshSettings(review:false),deviceLogin:false){completed=true}
        try await wait(store)
        let persisted=try Data(contentsOf:AccountVault.location)
        try ensure(!completed && DeviceLogin.read()==dummy && persisted==original && defaults.bool(forKey:"auto.OpenReview"),
                   "Invalid PIN disabled working automatic login or changed saved options")
        print("PASS rejected PIN preserves vault, settings and device automatic login")
        let off=RefreshSettings(review:false,ieee:true,trackers:false,interval:0)
        let selective=dummy.forRefresh(false,true,false)
        store.save(dummy,remember:true,pass:"",face:false,settings:off,deviceLogin:true){completed=true}
        try await wait(store)
        store.lock()
        try ensure(completed && DeviceLogin.read()==selective && store.list.empty,"Disabled platform leaked into device login")
        try ensure(await Credentials().refreshAccounts()==selective,"Disabled platform restored on fresh instance")
        print("PASS per-platform deactivation excludes disabled account after restart")
        try ensure(await store.refreshAccounts().trackers==nil,"Manual links used for timed refresh")
        try ensure(await store.refreshAccounts(manual:true)==dummy.forRefresh(false,true,true),"Manual-only link unavailable")
        try ensure(await Credentials().refreshAccounts(manual:true).trackers==nil,"Manual-only links persisted outside vault")
        print("PASS manual-only Elsevier link scoped to unlocked session and explicit refresh")
        let fallback=Credentials(writeLogin:{_ in throw SubmissionReadError("Synthetic device storage unavailable")})
        fallback.unlock(pin){}
        try await wait(fallback)
        try ensure(!fallback.locked && fallback.list==dummy && !fallback.status.isEmpty,"Device failure blocked local editing")
        var changed=dummy
        changed.ieee=AccountSecret(account:"replacement@example.invalid",password:"synthetic-new")
        for key in ["reset.OpenReview","reset.IEEE"]{defaults.removeObject(forKey:key)}
        for key in ["connected.IEEE","connected.OpenReview","paused.IEEE","denied.IEEE"]{defaults.set(true,forKey:key)}
        completed=false
        fallback.save(changed,remember:true,pass:"",face:false,settings:off,deviceLogin:true){completed=true}
        try await wait(fallback)
        try ensure(!completed && !fallback.status.isEmpty && !defaults.bool(forKey:DeviceLogin.option),"Device failure hidden")
        try ensure(defaults.bool(forKey:"reset.IEEE") && !defaults.bool(forKey:"connected.IEEE") &&
                   !defaults.bool(forKey:"paused.IEEE") && !defaults.bool(forKey:"denied.IEEE") &&
                   !defaults.bool(forKey:"reset.OpenReview") && defaults.bool(forKey:"connected.OpenReview"),
                   "Account switch left old connection active or reset unrelated platform")
        fallback.lock()
        try ensure(await fallback.refreshAccounts()==changed.forRefresh(false,true,false),"Fallback used stale or disabled account")
        try ensure(DeviceLogin.read()==nil,"Previous vault revision was accepted")
        let fresh=Credentials()
        try ensure(await fresh.refreshAccounts().empty,"Old login survived failed enrollment")
        fresh.unlock(pin){}
        try await wait(fresh)
        try ensure(fresh.list==changed,"New credentials were not committed")
        print("PASS optional device storage failure keeps new vault, switch flags and session consistent")
        let nextPin="next-fixture-pin"
        fresh.save(changed,remember:true,pass:nextPin,face:false,settings:off,deviceLogin:true){completed=true}
        fresh.lock()
        try await wait(fresh)
        try ensure(!completed && fresh.locked && fresh.list.empty,"Background save reopened the editor")
        try ensure(DeviceLogin.read()==changed.forRefresh(false,true,false),"Device login did not update after PIN change")
        fresh.unlock(pin){}
        try await wait(fresh)
        try ensure(fresh.locked,"Old PIN still works")
        fresh.unlock(nextPin){}
        try await wait(fresh)
        try ensure(fresh.list==changed,"New PIN failed")
        print("PASS save during lock, PIN change and earlier PIN rejection")
        fresh.save(changed,remember:true,pass:"",face:false,settings:off,deviceLogin:false){completed=true}
        try await wait(fresh)
        fresh.lock()
        try ensure(completed && DeviceLogin.read()==nil && !defaults.bool(forKey:DeviceLogin.option),"Device login not removed")
        try ensure(await fresh.refreshAccounts(manual:true)==changed.forRefresh(false,true,true),"Manual refresh after device opt-out")
        let later=Credentials()
        try ensure(await later.refreshAccounts().empty,"Revoked login returned after relaunch")
        later.unlock(nextPin){}
        try await wait(later)
        completed=false
        later.save(.init(),remember:true,pass:"",face:false,settings:RefreshSettings(interval:0),deviceLogin:false){completed=true}
        try await wait(later)
        try ensure(completed && !FileManager.default.fileExists(atPath:AccountVault.location.path) &&
                   DeviceLogin.read()==nil && later.list.empty,"Deleting saved accounts retained login information")
        print("PASS revoke device login, manual unlock and remove synthetic accounts")
        later.save(dummy,remember:false,pass:"",face:false,settings:off,deviceLogin:false){}
        try await wait(later)
        try ensure(await later.refreshAccounts()==selective,"Session-only account selection ignored")
        later.save(dummy,remember:true,pass:pin,face:false,settings:off,deviceLogin:false){}
        later.lock()
        try await wait(later)
        try ensure(later.locked && later.list.empty,"Session-only credentials visible after first vault save in background")
        later.unlock(pin){}
        try await wait(later)
        try ensure(later.list==dummy,"First vault save lost session-only credentials")
        later.save(.init(),remember:true,pass:"",face:false,settings:RefreshSettings(interval:0),deviceLogin:false){}
        try await wait(later)
        try ensure(await later.refreshAccounts(manual:true).empty,"Manual links survived account deletion")
        print("PASS session-only account converted to protected storage while locked")
        print("PASS synthetic account restart")
    }
}
#endif
