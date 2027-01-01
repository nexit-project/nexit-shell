#pragma once

#include <QCoreApplication>
#include <QPointer>
#include <QThreadPool>

#include <coroutine>
#include <exception>
#include <memory>
#include <optional>
#include <type_traits>
#include <utility>

namespace nexit {

namespace detail {
struct Nothing {};
template<class T> using Stored = std::conditional_t<std::is_void_v<T>, Nothing, T>;

template<class T> struct Outcome {
    std::optional<Stored<T>> value;
    std::exception_ptr error;
    std::coroutine_handle<> waiting;

    [[nodiscard]] bool ready() const { return value || error; }
    T take()
    {
        if (error) std::rethrow_exception(error);
        if constexpr (!std::is_void_v<T>) return std::move(*value);
    }
};

template<class T> struct Wait {
    std::shared_ptr<Outcome<T>> outcome;
    [[nodiscard]] bool await_ready() const { return outcome->ready(); }
    void await_suspend(std::coroutine_handle<> h) { outcome->waiting = h; }
    T await_resume() { return outcome->take(); }
};
} // namespace detail

/// Work that goes on over several turns of the event loop, always on the GUI
/// thread. It starts at once and ends also if nobody waits for it.
template<class T = void> class [[nodiscard]] Task {
    template<class U> struct Return {
        std::shared_ptr<detail::Outcome<U>> outcome = std::make_shared<detail::Outcome<U>>();
        void return_value(U v) { outcome->value = std::move(v); }
    };
    struct ReturnNothing {
        std::shared_ptr<detail::Outcome<void>> outcome = std::make_shared<detail::Outcome<void>>();
        void return_void() { outcome->value.emplace(); }
    };
    struct Final {
        bool await_ready() noexcept { return false; }
        template<class P> std::coroutine_handle<> await_suspend(std::coroutine_handle<P> h) noexcept
        {
            const auto next = h.promise().outcome->waiting;
            h.destroy();
            return next ? next : std::noop_coroutine();
        }
        void await_resume() noexcept {}
    };

public:
    struct promise_type : std::conditional_t<std::is_void_v<T>, ReturnNothing, Return<std::conditional_t<std::is_void_v<T>, int, T>>> {
        Task get_return_object() { return Task(this->outcome); }
        std::suspend_never initial_suspend() noexcept { return {}; }
        Final final_suspend() noexcept { return {}; }
        void unhandled_exception() { this->outcome->error = std::current_exception(); }
    };

    auto operator co_await() const { return detail::Wait<T>{m_outcome}; }
    [[nodiscard]] bool done() const { return m_outcome->ready(); }
    /// Nobody waits; an error in it is nobody's.
    void detach() const {}

private:
    explicit Task(std::shared_ptr<detail::Outcome<T>> o) : m_outcome(std::move(o)) {}
    std::shared_ptr<detail::Outcome<T>> m_outcome;
};

/// An answer that comes later, from a person for example.
template<class T> class Answer {
public:
    void give(T v) const
    {
        if (m_outcome->ready()) return;
        m_outcome->value = std::move(v);
        if (const auto h = std::exchange(m_outcome->waiting, nullptr)) h.resume();
    }
    auto operator co_await() const { return detail::Wait<T>{m_outcome}; }

private:
    std::shared_ptr<detail::Outcome<T>> m_outcome = std::make_shared<detail::Outcome<T>>();
};

/// Runs `work` on another thread. What waits for it goes on afterwards, unless
/// `owner` is gone by then: so it may use its `this`. It is dropped then.
template<class F> class Background {
    using T = std::invoke_result_t<F>;

public:
    Background(const QObject *owner, F work) : m_owner(owner), m_work(std::move(work)) {}
    [[nodiscard]] bool await_ready() const { return false; }
    void await_suspend(std::coroutine_handle<> h)
    {
        QThreadPool::globalInstance()->start([outcome = m_outcome, work = std::move(m_work), owner = m_owner, h]() mutable {
            try {
                if constexpr (std::is_void_v<T>) {
                    work();
                    outcome->value.emplace();
                } else {
                    outcome->value = work();
                }
            } catch (...) {
                outcome->error = std::current_exception();
            }
            if (auto *app = QCoreApplication::instance()) QMetaObject::invokeMethod(app, [owner = std::move(owner), h] {
                if (owner) h.resume();
                else h.destroy();
            }, Qt::QueuedConnection);
        });
    }
    T await_resume() { return m_outcome->take(); }

private:
    QPointer<const QObject> m_owner;
    F m_work;
    std::shared_ptr<detail::Outcome<T>> m_outcome = std::make_shared<detail::Outcome<T>>();
};

} // namespace nexit
